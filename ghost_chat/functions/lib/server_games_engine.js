"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.publicGameView = exports.applyGameAction = exports.createGameState = void 0;
// Web Crypto is available in both Node.js and Cloudflare Workers. Keep the
// game engine portable so the same rules run on Firebase and the free Worker.
const randomInt = (maxOrMin, upperExclusive) => {
    const min = upperExclusive === undefined ? 0 : maxOrMin;
    const max = upperExclusive === undefined ? maxOrMin : upperExclusive - maxOrMin;
    if (!Number.isInteger(max) || max < 1 || max > 4294967296) {
        throw new RangeError('randomInt max must be between 1 and 2^32');
    }
    const ceiling = Math.floor(4294967296 / max) * max;
    const buffer = new Uint32Array(1);
    let value;
    do {
        globalThis.crypto.getRandomValues(buffer);
        value = buffer[0];
    } while (value >= ceiling);
    return min + value % max;
};
const shuffle = (values) => {
    for (let i = values.length - 1; i > 0; i--) {
        const j = randomInt(i + 1);
        [values[i], values[j]] = [values[j], values[i]];
    }
    return values;
};
const createGameState = (game, players) => {
    if (game === 'tavla') {
        if (players.length !== 2)
            throw new Error('Tavla iki oyuncu ister.');
        const points = Array(24).fill(0);
        points[23] = 2;
        points[12] = 5;
        points[7] = 3;
        points[5] = 5;
        points[0] = -2;
        points[11] = -5;
        points[16] = -3;
        points[18] = -5;
        return {
            kind: 'tavla', players: [...players], points,
            bars: [0, 0], borneOff: [0, 0], turnIndex: randomInt(2), phase: 'roll',
            dice: [], scores: [0, 0], status: 'playing',
            lastAction: 'Oyun başladı · zar sırası bekleniyor',
        };
    }
    if (players.length !== 4)
        throw new Error('Okey dört oyuncu ister.');
    const tiles = [];
    for (let color = 0; color < 4; color++) {
        for (let value = 1; value <= 13; value++) {
            for (let copy = 0; copy < 2; copy++) {
                tiles.push({ id: `${color}-${value}-${copy}`, color, value, wild: false, fake: false });
            }
        }
    }
    tiles.push({ id: 'fake-0', color: -1, value: 0, wild: false, fake: true }, { id: 'fake-1', color: -1, value: 0, wild: false, fake: true });
    shuffle(tiles);
    const indicatorIndex = tiles.findIndex((tile) => !tile.fake);
    const indicator = tiles.splice(indicatorIndex, 1)[0];
    const jokerValue = indicator.value === 13 ? 1 : indicator.value + 1;
    for (const tile of tiles) {
        if (tile.fake) {
            // Fake jokers represent the printed tile that became the joker; they are
            // not wild and must remain distinct from the two actual wild tiles.
            tile.color = indicator.color;
            tile.value = jokerValue;
        }
        else {
            tile.wild = tile.color === indicator.color && tile.value === jokerValue;
        }
    }
    const hands = {};
    for (const uid of players)
        hands[uid] = [];
    const firstPlayer = randomInt(4);
    const initialHandSize = game === 'okey_101' ? 21 : 14;
    for (let round = 0; round < initialHandSize; round++) {
        for (let seat = 0; seat < 4; seat++)
            hands[players[(firstPlayer + seat) % 4]].push(tiles.pop());
    }
    hands[players[firstPlayer]].push(tiles.pop());
    for (const hand of Object.values(hands))
        hand.sort((a, b) => a.color - b.color || a.value - b.value);
    return {
        kind: 'okey', game, players: [...players], turnIndex: firstPlayer, phase: 'discard',
        hands, stock: tiles, discards: [], indicator, scores: Object.fromEntries(players.map((p) => [p, 0])),
        opened: Object.fromEntries(players.map((p) => [p, false])), tableMelds: [],
        status: 'playing', lastAction: 'Taşlar dağıtıldı · ilk oyuncu taş atmalı',
    };
};
exports.createGameState = createGameState;
const validMeld = (tiles) => {
    if (tiles.length < 3 || tiles.length > 13)
        return false;
    const wilds = tiles.filter((tile) => tile.wild).length;
    const natural = tiles.filter((tile) => !tile.wild);
    const setValid = (() => {
        if (natural.length === 0)
            return tiles.length <= 4;
        const value = natural[0].value;
        const colors = new Set(natural.map((tile) => tile.color));
        return natural.every((tile) => tile.value === value) &&
            colors.size === natural.length && natural.length + wilds <= 4;
    })();
    if (setValid)
        return true;
    if (natural.length === 0)
        return false;
    const color = natural[0].color;
    if (!natural.every((tile) => tile.color === color))
        return false;
    const values = new Set(natural.map((tile) => tile.value));
    if (values.size !== natural.length)
        return false;
    for (let start = 1; start + tiles.length - 1 <= 13; start++) {
        const run = new Set(Array.from({ length: tiles.length }, (_, index) => start + index));
        if (natural.every((tile) => run.has(tile.value)) &&
            natural.length + wilds === tiles.length)
            return true;
    }
    return false;
};
const createMeld = (tiles) => {
    const wilds = tiles.filter((tile) => tile.wild);
    if (wilds.length > 2)
        return null;
    const natural = tiles.filter((tile) => !tile.wild);
    const assign = (index, assignments) => {
        if (index === wilds.length) {
            const resolved = tiles.map((tile) => {
                const assignment = assignments[tile.id];
                return assignment ? { ...tile, ...assignment, wild: false } : tile;
            });
            return validMeld(resolved) ? { tiles: [...tiles], wildAssignments: { ...assignments } } : null;
        }
        const tile = wilds[index];
        for (let color = 0; color < 4; color++) {
            for (let value = 1; value <= 13; value++) {
                if (natural.some((item) => item.color === color && item.value === value) ||
                    Object.values(assignments).some((item) => item.color === color && item.value === value))
                    continue;
                assignments[tile.id] = { color, value };
                const result = assign(index + 1, assignments);
                if (result)
                    return result;
            }
        }
        return null;
    };
    return assign(0, {});
};
const mergeMeld = (meld, incoming) => {
    const assigned = meld.tiles.map((tile) => {
        const value = meld.wildAssignments[tile.id];
        return value ? { ...tile, ...value, wild: false } : tile;
    });
    return createMeld([...assigned, ...incoming]);
};
const canPartition = (hand, require101) => {
    if (hand.length !== 14)
        return false;
    const memo = new Map();
    const search = (remaining) => {
        if (remaining.length === 0)
            return true;
        const key = remaining.map((tile) => tile.id).sort((a, b) => a.localeCompare(b)).join('|');
        if (memo.has(key))
            return memo.get(key);
        const candidates = [];
        // Generate melds containing the first tile, pruning oversized sets and runs.
        for (let mask = 1; mask < (1 << remaining.length); mask++) {
            if ((mask & 1) === 0)
                continue;
            const group = remaining.filter((_, index) => (mask & (1 << index)) !== 0);
            if (group.length <= 13 && validMeld(group))
                candidates.push(group);
        }
        for (const group of candidates) {
            const ids = new Set(group.map((tile) => tile.id));
            const rest = remaining.filter((tile) => !ids.has(tile.id));
            if (require101) {
                const handPoints = group.reduce((sum, tile) => sum + (tile.wild ? 0 : tile.value), 0);
                if (search101(rest, handPoints, memo)) {
                    memo.set(key, true);
                    return true;
                }
            }
            else if (search(rest)) {
                memo.set(key, true);
                return true;
            }
        }
        memo.set(key, false);
        return false;
    };
    return require101 ? search101(hand, 0, memo) : search(hand);
};
const search101 = (remaining, points, memo) => {
    if (remaining.length === 0)
        return points >= 101;
    const key = `101:${points}:${remaining.map((tile) => tile.id).sort((a, b) => a.localeCompare(b)).join('|')}`;
    if (memo.has(key))
        return memo.get(key);
    for (let mask = 1; mask < (1 << remaining.length); mask++) {
        if ((mask & 1) === 0)
            continue;
        const group = remaining.filter((_, index) => (mask & (1 << index)) !== 0);
        if (group.length < 3 || group.length > 13 || !validMeld(group))
            continue;
        const ids = new Set(group.map((tile) => tile.id));
        const rest = remaining.filter((tile) => !ids.has(tile.id));
        const added = group.reduce((sum, tile) => sum + (tile.wild ? 0 : tile.value), 0);
        if (search101(rest, points + added, memo)) {
            memo.set(key, true);
            return true;
        }
    }
    memo.set(key, false);
    return false;
};
const isSevenPairs = (hand) => {
    if (hand.length !== 14)
        return false;
    const wilds = hand.filter((tile) => tile.wild).length;
    const counts = new Map();
    for (const tile of hand) {
        if (!tile.wild) {
            const key = `${tile.color}:${tile.value}`;
            counts.set(key, (counts.get(key) ?? 0) + 1);
        }
    }
    let singles = 0;
    let pairs = 0;
    for (const count of counts.values()) {
        pairs += Math.floor(count / 2);
        singles += count % 2;
    }
    if (singles > wilds)
        return false;
    const wildPairs = Math.floor((wilds - singles) / 2);
    return pairs + singles + wildPairs >= 7;
};
const okeyWinner = (state, uid) => {
    const hand = state.hands[uid];
    if (state.game === 'okey_classic')
        return canPartition(hand, false) || isSevenPairs(hand);
    return canPartition(hand, true);
};
const nextTurn = (state) => {
    state.turnIndex = (state.turnIndex + 1) % state.players.length;
    state.phase = 'draw';
};
const currentUid = (state) => state.players[state.turnIndex];
const side = (playerIndex) => playerIndex === 0 ? 1 : -1;
const tavlaDestination = (state, playerIndex, from, die) => {
    const direction = playerIndex === 0 ? -1 : 1;
    const ownSign = side(playerIndex);
    if (from === 'bar') {
        const entry = playerIndex === 0 ? 24 - die : die - 1;
        return state.points[entry] * (playerIndex === 0 ? 1 : -1) < -1 ? null : entry;
    }
    if (from < 0 || from > 23 || state.points[from] * ownSign <= 0)
        return null;
    const to = from + direction * die;
    if (to >= 0 && to < 24)
        return state.points[to] * ownSign < -1 ? null : to;
    const inHome = playerIndex === 0 ? from <= 5 : from >= 18;
    const overshoot = playerIndex === 0 ? die > from + 1 : die > 24 - from;
    if (!inHome || (overshoot && state.points.some((count, index) => playerIndex === 0 ? index > from && index <= 5 && count > 0 : index < from && index >= 18 && count < 0)))
        return null;
    return 'off';
};
const hasTavlaMove = (state, playerIndex, dice) => {
    for (const die of dice) {
        if (state.bars[playerIndex] > 0) {
            if (tavlaDestination(state, playerIndex, 'bar', die) != null)
                return true;
        }
        else {
            for (let from = 0; from < 24; from++) {
                if (state.points[from] * side(playerIndex) > 0 &&
                    tavlaDestination(state, playerIndex, from, die) != null)
                    return true;
            }
        }
    }
    return false;
};
const advanceTavla = (state) => {
    state.turnIndex = (state.turnIndex + 1) % 2;
    state.phase = 'roll';
    state.dice = [];
};
const simulateTavlaMove = (state, playerIndex, from, die) => {
    const points = [...state.points];
    const bars = [...state.bars];
    const borneOff = [...state.borneOff];
    const sign = side(playerIndex);
    const destination = tavlaDestination(state, playerIndex, from, die);
    if (destination == null)
        return null;
    if (from === 'bar')
        bars[playerIndex]--;
    else
        points[from] -= sign;
    if (destination === 'off')
        borneOff[playerIndex]++;
    else {
        if (points[destination] === -sign) {
            points[destination] = 0;
            bars[1 - playerIndex]++;
        }
        points[destination] += sign;
    }
    return { points, bars, borneOff };
};
const maxPlayableDice = (board, playerIndex, dice, memo = new Map()) => {
    if (dice.length === 0 || board.borneOff[playerIndex] === 15)
        return 0;
    const key = `${playerIndex}:${board.points.join(',')}:${board.bars.join(',')}:${board.borneOff.join(',')}:${[...dice].sort((a, b) => a - b).join(',')}`;
    const cached = memo.get(key);
    if (cached != null)
        return cached;
    let best = 0;
    const sign = playerIndex === 0 ? 1 : -1;
    for (let dieIndex = 0; dieIndex < dice.length; dieIndex++) {
        const die = dice[dieIndex];
        if (dieIndex > 0 && dice.slice(0, dieIndex).includes(die))
            continue;
        const sources = board.bars[playerIndex] > 0
            ? ['bar']
            : board.points.flatMap((count, point) => count * sign > 0 ? [point] : []);
        for (const from of sources) {
            const next = simulateTavlaMove(board, playerIndex, from, die);
            if (!next)
                continue;
            const remaining = dice.filter((_, index) => index !== dieIndex);
            best = Math.max(best, 1 + maxPlayableDice(next, playerIndex, remaining, memo));
            if (best === dice.length) {
                memo.set(key, best);
                return best;
            }
        }
    }
    memo.set(key, best);
    return best;
};
const applyTavlaMove = (state, uid, action) => {
    const playerIndex = state.turnIndex;
    if (state.bars[playerIndex] > 0 && action.from !== 'bar') {
        throw new Error('Önce bardaki taşını oyuna sokmalısın.');
    }
    const dieIndex = state.dice.indexOf(action.die);
    if (dieIndex < 0)
        throw new Error('Bu zar kullanılabilir değil.');
    const to = tavlaDestination(state, playerIndex, action.from, action.die);
    if (to == null)
        throw new Error('Bu hamle tavla kurallarına uygun değil.');
    const maximum = maxPlayableDice(state, playerIndex, state.dice);
    const nextBoard = simulateTavlaMove(state, playerIndex, action.from, action.die);
    const remainingDice = state.dice.filter((_, index) => index !== dieIndex);
    const afterThisMove = maxPlayableDice(nextBoard, playerIndex, remainingDice);
    if (1 + afterThisMove < maximum)
        throw new Error('Zarları mümkün olan en fazla sayıda oynamalısın.');
    if (maximum === 1 && state.dice.length === 2 && state.dice[0] !== state.dice[1]) {
        const higher = Math.max(...state.dice);
        const higherPlayable = state.dice.some((die, index) => die === higher &&
            (state.bars[playerIndex] > 0
                ? tavlaDestination(state, playerIndex, 'bar', die) != null
                : state.points.some((count, point) => count * side(playerIndex) > 0 && tavlaDestination(state, playerIndex, point, die) != null)));
        if (higherPlayable && action.die !== higher)
            throw new Error('Yalnızca bir zar oynanabiliyorsa yüksek zarı kullanmalısın.');
    }
    const sign = side(playerIndex);
    if (action.from === 'bar') {
        state.bars[playerIndex]--;
    }
    else {
        state.points[action.from] -= sign;
    }
    if (to === 'off') {
        state.borneOff[playerIndex]++;
    }
    else {
        if (state.points[to] === -sign) {
            state.points[to] = 0;
            state.bars[1 - playerIndex]++;
        }
        state.points[to] += sign;
    }
    state.dice.splice(dieIndex, 1);
    state.lastAction = `${uid} · ${action.from === 'bar' ? 'bar' : action.from + 1} → ${to === 'off' ? 'dışarı' : to + 1}`;
    if (state.borneOff[playerIndex] === 15) {
        state.status = 'finished';
        state.winnerUid = uid;
        const loser = 1 - playerIndex;
        const backgammon = state.borneOff[loser] === 0 &&
            (state.bars[loser] > 0 || state.points.some((count, index) => playerIndex === 0 ? index >= 18 && count < 0 : index <= 5 && count > 0));
        state.scores[playerIndex] += state.borneOff[loser] === 0 ? (backgammon ? 3 : 2) : 1;
    }
    else if (state.dice.length === 0 || !hasTavlaMove(state, playerIndex, state.dice)) {
        advanceTavla(state);
    }
};
const applyGameAction = (state, uid, action) => {
    if (state.status !== 'playing' || currentUid(state) !== uid)
        throw new Error('Sıra sende değil.');
    if (state.kind === 'tavla') {
        if (action.type === 'roll') {
            if (state.phase !== 'roll')
                throw new Error('Önce eldeki zarları oyna.');
            const d1 = randomInt(1, 7);
            const d2 = randomInt(1, 7);
            state.dice = d1 === d2 ? [d1, d1, d1, d1] : [d1, d2];
            state.phase = 'move';
            if (!hasTavlaMove(state, state.turnIndex, state.dice))
                advanceTavla(state);
            state.lastAction = `${uid} zar attı: ${d1} · ${d2}`;
            return state;
        }
        if (action.type === 'move') {
            applyTavlaMove(state, uid, action);
            return state;
        }
        if (action.type === 'end_turn') {
            if (state.phase !== 'move' || hasTavlaMove(state, state.turnIndex, state.dice))
                throw new Error('Oynanabilir zar varken tur bitirilemez.');
            advanceTavla(state);
            return state;
        }
        throw new Error('Bu hamle Tavla için geçerli değil.');
    }
    const hand = state.hands[uid];
    if (action.type === 'draw_stock') {
        if (state.phase !== 'draw' || state.stock.length === 0)
            throw new Error('Kapalı desteden taş çekilemiyor.');
        hand.push(state.stock.pop());
        state.phase = 'discard';
        state.lastAction = `${uid} kapalı desteden taş çekti`;
        return state;
    }
    if (action.type === 'draw_discard') {
        if (state.phase !== 'draw' || state.discards.length === 0)
            throw new Error('Açıkta taş yok.');
        hand.push(state.discards.pop());
        state.phase = 'discard';
        state.lastAction = `${uid} açık taştan çekti`;
        return state;
    }
    if (state.game === 'okey_101' && action.type === 'open_melds') {
        if (state.phase !== 'discard' || state.opened[uid])
            throw new Error('Masa açılışı için sıra veya durum uygun değil.');
        if (!Array.isArray(action.melds) || action.melds.length === 0 || action.melds.length > 7)
            throw new Error('Açılış grupları geçersiz.');
        const used = new Set();
        const melds = [];
        let points = 0;
        for (const ids of action.melds) {
            if (!Array.isArray(ids) || ids.length < 3 || ids.length > 13)
                throw new Error('Her seri veya grup 3–13 taş olmalı.');
            const tiles = ids.map((id) => {
                if (used.has(id))
                    throw new Error('Bir taş açılışta iki kez kullanılamaz.');
                used.add(id);
                const tile = hand.find((item) => item.id === id);
                if (!tile)
                    throw new Error('Seçilen taş elinde değil.');
                return tile;
            });
            const meld = createMeld(tiles);
            if (!meld)
                throw new Error('Geçersiz seri veya grup var.');
            points += meld.tiles.reduce((sum, tile) => sum + (meld.wildAssignments[tile.id]?.value ?? tile.value), 0);
            melds.push(meld);
        }
        if (points < 101)
            throw new Error(`Açılış toplamı 101 olmalı (şu an ${points}).`);
        if (used.size >= hand.length)
            throw new Error('Eli bitirmek için son taşı atmalısın; açılışta en az bir taş tut.');
        state.hands[uid] = hand.filter((tile) => !used.has(tile.id));
        state.tableMelds.push(...melds);
        state.opened[uid] = true;
        state.lastAction = `${uid} ${points} ile açtı`;
        return state;
    }
    if (state.game === 'okey_101' && action.type === 'open_pairs') {
        if (state.phase !== 'discard' || state.opened[uid])
            throw new Error('Çift açılışı için sıra veya durum uygun değil.');
        if (!Array.isArray(action.pairs) || action.pairs.length < 5 || action.pairs.length > 11)
            throw new Error('Çift açmak için en az 5 çift gerekir.');
        const used = new Set();
        const pairs = [];
        for (const ids of action.pairs) {
            if (!Array.isArray(ids) || ids.length !== 2 || ids[0] === ids[1] || ids.some((id) => used.has(id)))
                throw new Error('Her çift iki farklı taş olmalı.');
            const pair = ids.map((id) => hand.find((tile) => tile.id === id));
            if (pair.some((tile) => !tile))
                throw new Error('Çiftteki taş elinde değil.');
            const [a, b] = pair;
            if (!((a.wild || b.wild) || (a.color === b.color && a.value === b.value)))
                throw new Error('Çift taşlar aynı renk ve sayı olmalı.');
            used.add(a.id);
            used.add(b.id);
            const assignments = {};
            if (a.wild && !b.wild)
                assignments[a.id] = { color: b.color, value: b.value };
            if (b.wild && !a.wild)
                assignments[b.id] = { color: a.color, value: a.value };
            if (a.wild && b.wild) {
                assignments[a.id] = { color: 0, value: 1 };
                assignments[b.id] = { color: 0, value: 1 };
            }
            pairs.push({ tiles: [a, b], wildAssignments: assignments });
        }
        if (used.size >= hand.length)
            throw new Error('Eli bitirmek için son taşı atmalısın; çift açılışında en az bir taş tut.');
        state.hands[uid] = hand.filter((tile) => !used.has(tile.id));
        state.tableMelds.push(...pairs);
        state.opened[uid] = true;
        state.lastAction = `${uid} ${pairs.length} çift açtı`;
        return state;
    }
    if (state.game === 'okey_101' && action.type === 'lay_meld') {
        if (state.phase !== 'discard' || !state.opened[uid])
            throw new Error('Önce 101 veya çift açmalısın.');
        if (!Array.isArray(action.tileIds) || action.tileIds.length < 3 || action.tileIds.length > 13)
            throw new Error('İşlenecek seri veya grup geçersiz.');
        const tiles = action.tileIds.map((id) => hand.find((tile) => tile.id === id));
        if (tiles.some((tile) => !tile) || new Set(action.tileIds).size !== action.tileIds.length)
            throw new Error('Seçilen taşlar elinde değil veya yineleniyor.');
        const meld = createMeld(tiles);
        if (!meld)
            throw new Error('Geçersiz seri veya grup.');
        if (action.tileIds.length >= hand.length)
            throw new Error('Eli bitirmek için son taşı atmalısın; masaya işlerken en az bir taş tut.');
        const used = new Set(action.tileIds);
        state.hands[uid] = hand.filter((tile) => !used.has(tile.id));
        state.tableMelds.push(meld);
        state.lastAction = `${uid} masaya seri işledi`;
        return state;
    }
    if (state.game === 'okey_101' && action.type === 'add_to_meld') {
        if (state.phase !== 'discard' || !state.opened[uid])
            throw new Error('Önce 101 veya çift açmalısın.');
        const meld = state.tableMelds[action.meldIndex];
        const tile = hand.find((item) => item.id === action.tileId);
        if (!meld || !tile)
            throw new Error('Masa grubu veya taş bulunamadı.');
        if (meld.tiles.length < 3)
            throw new Error('Açılmış çift grubuna tek taş eklenemez.');
        const extended = mergeMeld(meld, [tile]);
        if (!extended)
            throw new Error('Bu taş seçilen seriye veya gruba işlenemiyor.');
        if (hand.length === 1)
            throw new Error('Eli bitirmek için son taşı atmalısın; masaya işlerken en az bir taş tut.');
        state.tableMelds[action.meldIndex] = extended;
        state.hands[uid] = hand.filter((item) => item.id !== tile.id);
        state.lastAction = `${uid} masadaki gruba taş işledi`;
        return state;
    }
    if (state.game === 'okey_101' && action.type === 'replace_wild') {
        if (state.phase !== 'discard' || !state.opened[uid])
            throw new Error('Önce 101 veya çift açmalısın.');
        const meld = state.tableMelds[action.meldIndex];
        const assignment = meld?.wildAssignments[action.wildTileId];
        const jokerIndex = meld?.tiles.findIndex((tile) => tile.id === action.wildTileId) ?? -1;
        const replacement = hand.find((tile) => tile.id === action.replacementTileId);
        if (!meld || !assignment || jokerIndex < 0 || !replacement)
            throw new Error('Masadaki joker veya elindeki taş bulunamadı.');
        if (replacement.wild || replacement.color !== assignment.color || replacement.value !== assignment.value) {
            throw new Error('Jokeri yalnızca temsil ettiği renk ve sayının doğal taşıyla alabilirsin.');
        }
        const tiles = [...meld.tiles];
        const [joker] = tiles.splice(jokerIndex, 1, replacement);
        const wildAssignments = { ...meld.wildAssignments };
        delete wildAssignments[action.wildTileId];
        state.tableMelds[action.meldIndex] = { tiles, wildAssignments };
        state.hands[uid] = hand.filter((tile) => tile.id !== replacement.id).concat(joker);
        state.lastAction = `${uid} jokeri yerine koydu ve eline aldı`;
        return state;
    }
    if (action.type === 'discard') {
        const expected = state.game === 'okey_101' || hand.length === 15;
        if (state.phase !== 'discard' || !expected)
            throw new Error('Önce taş çekmelisin.');
        const index = hand.findIndex((tile) => tile.id === action.tileId);
        if (index < 0)
            throw new Error('Bu taş elinde değil.');
        state.discards.push(hand.splice(index, 1)[0]);
        if ((state.game === 'okey_101' && hand.length === 0) ||
            (state.game === 'okey_classic' && okeyWinner(state, uid))) {
            state.status = 'finished';
            state.winnerUid = uid;
            if (state.game === 'okey_101') {
                for (const player of state.players) {
                    if (player === uid)
                        continue;
                    const penalty = state.opened[player]
                        ? state.hands[player].reduce((sum, tile) => sum + (tile.wild ? 25 : tile.value), 0)
                        : 202;
                    state.scores[player] -= penalty;
                    state.scores[uid] += penalty;
                }
            }
            else {
                state.scores[uid] = (state.scores[uid] ?? 0) + 1;
            }
            state.lastAction = `${uid} oyunu bitirdi!`;
        }
        else {
            state.lastAction = `${uid} taş attı`;
            nextTurn(state);
        }
        return state;
    }
    throw new Error('Bu hamle Okey için geçerli değil.');
};
exports.applyGameAction = applyGameAction;
const publicGameView = (state, uid) => {
    if (state.kind === 'okey') {
        return {
            kind: state.kind, game: state.game, players: state.players,
            turnUid: currentUid(state), turnIndex: state.turnIndex, phase: state.phase,
            stockCount: state.stock.length,
            discardTop: state.discards.length > 0 ? state.discards[state.discards.length - 1] : null,
            indicator: state.indicator, handCounts: Object.fromEntries(state.players.map((p) => [p, state.hands[p].length])),
            scores: state.scores, status: state.status, winnerUid: state.winnerUid,
            opened: state.opened, tableMelds: state.tableMelds,
            lastAction: state.lastAction, ownHand: state.hands[uid],
        };
    }
    return {
        kind: state.kind, players: state.players, turnUid: currentUid(state),
        turnIndex: state.turnIndex, points: state.points, bars: state.bars,
        borneOff: state.borneOff, phase: state.phase, dice: state.dice,
        scores: state.scores, status: state.status, winnerUid: state.winnerUid,
        lastAction: state.lastAction,
    };
};
exports.publicGameView = publicGameView;
//# sourceMappingURL=server_games_engine.js.map