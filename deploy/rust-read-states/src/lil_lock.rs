//! `lil`-inspired low-cost, cache-line-aligned synchronization primitives for Ghost Chat.
//!
//! Designed to eliminate GC pauses and minimize lock contention across millions
//! of concurrent Read-State reads/writes using sharded atomic RwLocks.

use std::cell::UnsafeCell;
use std::collections::hash_map::DefaultHasher;
use std::collections::HashMap;
use std::hash::{Hash, Hasher};
use std::ops::{Deref, DerefMut};
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};

const WRITER_BIT: usize = 1 << (usize::BITS - 1);

/// Cache-line aligned lightweight RwLock (`lil` style).
#[repr(align(64))]
pub struct LilRwLock<T> {
    state: AtomicUsize,
    acquires: AtomicU64,
    spins: AtomicU64,
    data: UnsafeCell<T>,
}

unsafe impl<T: Send> Send for LilRwLock<T> {}
unsafe impl<T: Send + Sync> Sync for LilRwLock<T> {}

pub struct LilReadGuard<'a, T> {
    lock: &'a LilRwLock<T>,
}

pub struct LilWriteGuard<'a, T> {
    lock: &'a LilRwLock<T>,
}

impl<T> LilRwLock<T> {
    pub fn new(value: T) -> Self {
        Self {
            state: AtomicUsize::new(0),
            acquires: AtomicU64::new(0),
            spins: AtomicU64::new(0),
            data: UnsafeCell::new(value),
        }
    }

    #[inline]
    pub fn read(&self) -> LilReadGuard<'_, T> {
        let mut backoff = 1u32;
        loop {
            let s = self.state.load(Ordering::Relaxed);
            if s & WRITER_BIT == 0 {
                if self
                    .state
                    .compare_exchange_weak(s, s + 1, Ordering::Acquire, Ordering::Relaxed)
                    .is_ok()
                {
                    self.acquires.fetch_add(1, Ordering::Relaxed);
                    return LilReadGuard { lock: self };
                }
            }
            self.spins.fetch_add(1, Ordering::Relaxed);
            for _ in 0..backoff {
                std::hint::spin_loop();
            }
            backoff = (backoff * 2).min(64);
        }
    }

    #[inline]
    pub fn write(&self) -> LilWriteGuard<'_, T> {
        let mut backoff = 1u32;
        loop {
            if self
                .state
                .compare_exchange_weak(0, WRITER_BIT, Ordering::Acquire, Ordering::Relaxed)
                .is_ok()
            {
                self.acquires.fetch_add(1, Ordering::Relaxed);
                return LilWriteGuard { lock: self };
            }
            self.spins.fetch_add(1, Ordering::Relaxed);
            for _ in 0..backoff {
                std::hint::spin_loop();
            }
            backoff = (backoff * 2).min(64);
        }
    }

    pub fn stats(&self) -> (u64, u64) {
        (
            self.acquires.load(Ordering::Relaxed),
            self.spins.load(Ordering::Relaxed),
        )
    }
}

impl<T> Deref for LilReadGuard<'_, T> {
    type Target = T;
    fn deref(&self) -> &Self::Target {
        unsafe { &*self.lock.data.get() }
    }
}

impl<T> Drop for LilReadGuard<'_, T> {
    fn drop(&mut self) {
        self.lock.state.fetch_sub(1, Ordering::Release);
    }
}

impl<T> Deref for LilWriteGuard<'_, T> {
    type Target = T;
    fn deref(&self) -> &Self::Target {
        unsafe { &*self.lock.data.get() }
    }
}

impl<T> DerefMut for LilWriteGuard<'_, T> {
    fn deref_mut(&mut self) -> &mut Self::Target {
        unsafe { &mut *self.lock.data.get() }
    }
}

impl<T> Drop for LilWriteGuard<'_, T> {
    fn drop(&mut self) {
        self.lock.state.store(0, Ordering::Release);
    }
}

/// 64-shard concurrent map protected by `LilRwLock` for zero-GC Read-States storage.
pub struct ShardedLilMap<K, V> {
    shards: Vec<LilRwLock<HashMap<K, V>>>,
}

impl<K: Eq + Hash, V> ShardedLilMap<K, V> {
    pub fn with_shards(count: usize) -> Self {
        let n = count.max(1).next_power_of_two();
        let mut shards = Vec::with_capacity(n);
        for _ in 0..n {
            shards.push(LilRwLock::new(HashMap::new()));
        }
        Self { shards }
    }

    #[inline]
    fn shard_for(&self, key: &K) -> &LilRwLock<HashMap<K, V>> {
        let mut hasher = DefaultHasher::new();
        key.hash(&mut hasher);
        let idx = (hasher.finish() as usize) & (self.shards.len() - 1);
        &self.shards[idx]
    }

    pub fn get_cloned(&self, key: &K) -> Option<V>
    where
        V: Clone,
    {
        self.shard_for(key).read().get(key).cloned()
    }

    pub fn upsert_with<F, R>(&self, key: K, f: F) -> R
    where
        F: FnOnce(&mut V) -> R,
        V: Default,
    {
        let mut guard = self.shard_for(&key).write();
        let entry = guard.entry(key).or_default();
        f(entry)
    }

    pub fn total_len(&self) -> usize {
        self.shards.iter().map(|s| s.read().len()).sum()
    }

    pub fn lock_metrics(&self) -> (u64, u64) {
        self.shards.iter().fold((0, 0), |(acc_a, acc_s), s| {
            let (a, sp) = s.stats();
            (acc_a + a, acc_s + sp)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use std::thread;

    #[test]
    fn lil_rwlock_handles_concurrent_updates() {
        let map = Arc::new(ShardedLilMap::<String, u64>::with_shards(16));
        let mut handles = Vec::new();
        for i in 0..8 {
            let m = Arc::clone(&map);
            handles.push(thread::spawn(move || {
                for _ in 0..250 {
                    m.upsert_with(format!("user_{}", i % 2), |v| *v += 1);
                }
            }));
        }
        for h in handles {
            h.join().unwrap();
        }
        assert_eq!(map.get_cloned(&"user_0".to_string()), Some(1000));
        assert_eq!(map.get_cloned(&"user_1".to_string()), Some(1000));
    }
}
