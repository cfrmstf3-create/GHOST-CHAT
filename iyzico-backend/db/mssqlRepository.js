/**
 * Ghost Chat - Microsoft SQL Server (MSSQL) Veri Erişim Katmanı
 *
 * Tüm sorgular parametreli T-SQL kullanır (SQL Injection korumalı).
 * Bilinen koleksiyonlar ilgili ilişkisel tablolara (users, posts, messages,
 * servers, calls, payments, user_inventory, push_tokens vb.) yazılır; tüm
 * dinamik/alt koleksiyonlar da dbo.app_documents üzerinden tam JSON sadakatiyle
 * saklanır.
 */

const crypto = require('crypto');
const { getPool, loadDriver } = require('./mssqlClient');

function escapeLike(input) {
  return String(input || '')
    .replace(/\[/g, '[[]')
    .replace(/%/g, '[%]')
    .replace(/_/g, '[_]');
}

function normalizeTr(input) {
  return String(input || '')
    .replace(/İ/g, 'i')
    .replace(/I/g, 'ı')
    .toLowerCase()
    .replace(/\u0307/g, '');
}

/**
 * Arama için katlama: büyük/küçük harf, Türkçe İ/I/ı ve aksanlar (ş→s, ğ→g,
 * ç→c, ö→o, ü→u, é→e …) yok sayılır. İstemcideki SearchText.fold ile aynı
 * mantıktadır.
 */
function foldSearch(input) {
  return String(input || '')
    .replace(/[İIı]/g, 'i')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/ß/g, 'ss')
    .replace(/[​-‍﻿]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

/** Sorguyu (en çok 5) benzersiz kelimeye böler; baştaki @ / # atılır. */
function searchTokens(input) {
  const out = [];
  for (const part of foldSearch(input).split(' ')) {
    const t = part.replace(/^[@#]+/, '').trim();
    if (t && !out.includes(t)) out.push(t);
    if (out.length >= 5) break;
  }
  return out;
}

/**
 * Bir sütunu aksan ve büyük/küçük harf duyarsız karşılaştırılabilir hale
 * getiren T-SQL ifadesi. CI_AI harmanlaması ş/ğ/ç/ö/ü/é ve İ'yi katlar;
 * noktasız ı ayrı bir harf olduğu için ayrıca i'ye çevrilir. Yalnızca sabit
 * sütun adlarıyla çağrılır (kullanıcı girdisi buraya girmez).
 */
function foldedColumn(column) {
  return `REPLACE(CAST(${column} AS NVARCHAR(MAX)) COLLATE Latin1_General_100_CI_AI, N'ı', N'i')`;
}

/**
 * Her kelimenin, verilen sütunlardan en az birinde geçmesini isteyen WHERE
 * parçası. Parametreler `@t0`, `@t1`… olarak `request`'e eklenir.
 */
function tokenMatchClause(request, sql, tokens, columns) {
  const parts = tokens.map((token, i) => {
    request.input(`t${i}`, sql.NVarChar(260), `%${escapeLike(token)}%`);
    return `(${columns.map((c) => `${foldedColumn(c)} LIKE @t${i}`).join(' OR ')})`;
  });
  return parts.length ? parts.join(' AND ') : '1 = 1';
}

function safeJsonParse(raw, fallback = null) {
  if (!raw || typeof raw !== 'string') return fallback;
  try {
    return JSON.parse(raw);
  } catch (_) {
    return fallback;
  }
}

function toDateOrNull(val) {
  if (!val) return null;
  if (val instanceof Date) return Number.isNaN(val.getTime()) ? null : val;
  if (typeof val === 'number') {
    const d = new Date(val);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  if (typeof val === 'string') {
    const d = new Date(val);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  return null;
}

function generateDocId() {
  return crypto.randomBytes(10).toString('hex');
}

// ---------------------------------------------------------------------------
// İlişkisel Tablo Senkronizasyonu (Upsert & Delete)
// ---------------------------------------------------------------------------

async function syncRelationalUpsert(pool, collection, id, doc) {
  const sql = loadDriver();
  const req = pool.request();
  const json = JSON.stringify(doc);

  switch (collection) {
    case 'users': {
      const hasText = (field) => doc[field] != null && String(doc[field]).trim() !== '';
      const username = String(doc.username || id).slice(0, 100);
      const fullName = String(doc.fullName || doc.displayName || username).slice(0, 150);
      const email = String(doc.email || `${id}@ghostchat.im`).slice(0, 255);
      const badgeStr = Array.isArray(doc.badge)
        ? doc.badge.join(',')
        : doc.badge != null
          ? String(doc.badge)
          : null;
      const touchUsername = hasText('username') ? 1 : 0;
      const touchFullName = hasText('fullName') || hasText('displayName') ? 1 : 0;
      const touchEmail = hasText('email') ? 1 : 0;
      const touchBio = Object.prototype.hasOwnProperty.call(doc, 'bio') && doc.bio != null ? 1 : 0;
      const touchPhoto = hasText('profileImageUrl') || hasText('photoUrl') ? 1 : 0;
      const touchVerified = Object.prototype.hasOwnProperty.call(doc, 'isVerified') ? 1 : 0;
      const touchPrivate = Object.prototype.hasOwnProperty.call(doc, 'isPrivate') ? 1 : 0;
      const touchOnline = Object.prototype.hasOwnProperty.call(doc, 'isOnline') ? 1 : 0;
      const touchLastSeen = Object.prototype.hasOwnProperty.call(doc, 'lastSeen') && doc.lastSeen != null ? 1 : 0;

      await req
        .input('id', sql.NVarChar(128), id)
        .input('username', sql.NVarChar(100), username)
        .input('username_lower', sql.NVarChar(100), normalizeTr(doc.username_lower || username).slice(0, 100))
        .input('email', sql.NVarChar(255), email)
        .input('full_name', sql.NVarChar(150), fullName)
        .input('full_name_lower', sql.NVarChar(150), normalizeTr(doc.fullName_lower || fullName).slice(0, 150))
        .input('bio', sql.NVarChar(sql.MAX), doc.bio != null ? String(doc.bio) : '')
        .input('profile_image_url', sql.NVarChar(1000), doc.profileImageUrl || doc.photoUrl || null)
        .input('badge', sql.NVarChar(255), badgeStr)
        .input('supporter_plan', sql.NVarChar(50), doc.supporterPlan || null)
        .input('supporter_since', sql.DateTime2(3), toDateOrNull(doc.supporterSince))
        .input('is_verified', sql.Bit, doc.isVerified ? 1 : 0)
        .input('is_private', sql.Bit, doc.isPrivate ? 1 : 0)
        .input('is_online', sql.Bit, doc.isOnline ? 1 : 0)
        .input('last_seen', sql.DateTime2(3), toDateOrNull(doc.lastSeen) || new Date())
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('touch_username', sql.Bit, touchUsername)
        .input('touch_full_name', sql.Bit, touchFullName)
        .input('touch_email', sql.Bit, touchEmail)
        .input('touch_bio', sql.Bit, touchBio)
        .input('touch_photo', sql.Bit, touchPhoto)
        .input('touch_verified', sql.Bit, touchVerified)
        .input('touch_private', sql.Bit, touchPrivate)
        .input('touch_online', sql.Bit, touchOnline)
        .input('touch_last_seen', sql.Bit, touchLastSeen)
        .query(`
          MERGE dbo.users AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            username = CASE WHEN @touch_username = 1 THEN @username ELSE target.username END,
            username_lower = CASE WHEN @touch_username = 1 THEN @username_lower ELSE target.username_lower END,
            email = CASE WHEN @touch_email = 1 THEN @email ELSE target.email END,
            full_name = CASE WHEN @touch_full_name = 1 THEN @full_name ELSE target.full_name END,
            full_name_lower = CASE WHEN @touch_full_name = 1 THEN @full_name_lower ELSE target.full_name_lower END,
            bio = CASE WHEN @touch_bio = 1 THEN @bio ELSE target.bio END,
            profile_image_url = CASE WHEN @touch_photo = 1 THEN @profile_image_url ELSE target.profile_image_url END,
            badge = COALESCE(@badge, target.badge),
            supporter_plan = COALESCE(@supporter_plan, target.supporter_plan),
            supporter_since = COALESCE(@supporter_since, target.supporter_since),
            is_verified = CASE WHEN @touch_verified = 1 THEN @is_verified ELSE target.is_verified END,
            is_private = CASE WHEN @touch_private = 1 THEN @is_private ELSE target.is_private END,
            is_online = CASE WHEN @touch_online = 1 THEN @is_online ELSE target.is_online END,
            last_seen = CASE WHEN @touch_last_seen = 1 THEN @last_seen ELSE target.last_seen END,
            extra_json = @extra_json,
            updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (
            id, username, username_lower, email, full_name, full_name_lower,
            bio, profile_image_url, badge, supporter_plan, supporter_since,
            is_verified, is_private, is_online, last_seen, extra_json
          ) VALUES (
            @id, @username, @username_lower, @email, @full_name, @full_name_lower,
            @bio, @profile_image_url, @badge, @supporter_plan, @supporter_since,
            @is_verified, @is_private, @is_online, @last_seen, @extra_json
          );
        `);
      break;
    }

    case 'posts': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('author_uid', sql.NVarChar(128), String(doc.authorUid || doc.userId || ''))
        .input('author_username', sql.NVarChar(100), doc.authorUsername || null)
        .input('author_name', sql.NVarChar(150), doc.authorName || null)
        .input('author_avatar', sql.NVarChar(1000), doc.authorAvatar || null)
        .input('content', sql.NVarChar(sql.MAX), String(doc.content || ''))
        .input('tag', sql.NVarChar(100), doc.tag || null)
        .input('image_url', sql.NVarChar(1000), doc.imageUrl || null)
        .input('video_url', sql.NVarChar(1000), doc.videoUrl || null)
        .input('likes_count', sql.Int, Number(doc.likesCount || doc.likes || 0))
        .input('comments_count', sql.Int, Number(doc.commentsCount || 0))
        .input('is_deleted', sql.Bit, doc.isDeleted ? 1 : 0)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('created_at', sql.DateTime2(3), toDateOrNull(doc.createdAt) || new Date())
        .query(`
          MERGE dbo.posts AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            content = @content,
            tag = @tag,
            image_url = @image_url,
            video_url = @video_url,
            likes_count = @likes_count,
            comments_count = @comments_count,
            is_deleted = @is_deleted,
            extra_json = @extra_json,
            updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (
            id, author_uid, author_username, author_name, author_avatar,
            content, tag, image_url, video_url, likes_count, comments_count,
            is_deleted, extra_json, created_at
          ) VALUES (
            @id, @author_uid, @author_username, @author_name, @author_avatar,
            @content, @tag, @image_url, @video_url, @likes_count, @comments_count,
            @is_deleted, @extra_json, @created_at
          );
        `);
      break;
    }

    case 'messages': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('chat_id', sql.NVarChar(256), String(doc.chatId || ''))
        .input('sender_uid', sql.NVarChar(128), String(doc.senderUid || ''))
        .input('receiver_uid', sql.NVarChar(128), String(doc.receiverUid || ''))
        .input('text', sql.NVarChar(sql.MAX), doc.text != null ? String(doc.text) : '')
        .input('is_encrypted', sql.Bit, doc.isEncrypted ? 1 : 0)
        .input('is_read', sql.Bit, doc.isRead ? 1 : 0)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('created_at', sql.DateTime2(3), toDateOrNull(doc.createdAt || doc.timestamp) || new Date())
        .query(`
          MERGE dbo.messages AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            text = @text,
            is_encrypted = @is_encrypted,
            is_read = @is_read,
            extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (
            id, chat_id, sender_uid, receiver_uid, text,
            is_encrypted, is_read, extra_json, created_at
          ) VALUES (
            @id, @chat_id, @sender_uid, @receiver_uid, @text,
            @is_encrypted, @is_read, @extra_json, @created_at
          );
        `);
      break;
    }

    case 'servers': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('name', sql.NVarChar(150), String(doc.name || 'Sunucu').slice(0, 150))
        .input('icon_emoji', sql.NVarChar(32), doc.iconEmoji ? String(doc.iconEmoji).slice(0, 32) : null)
        .input('owner_id', sql.NVarChar(128), String(doc.ownerId || ''))
        .input('description', sql.NVarChar(1000), doc.description ? String(doc.description).slice(0, 1000) : null)
        .input('code', sql.NVarChar(64), doc.code ? String(doc.code).slice(0, 64) : null)
        .input('category', sql.NVarChar(64), doc.category ? String(doc.category).slice(0, 64) : null)
        .input('member_count', sql.Int, Number(doc.memberCount || 1))
        .input('tags_json', sql.NVarChar(sql.MAX), Array.isArray(doc.tags) ? JSON.stringify(doc.tags) : null)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .query(`
          MERGE dbo.servers AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            name = @name,
            icon_emoji = @icon_emoji,
            description = @description,
            code = @code,
            category = @category,
            member_count = @member_count,
            tags_json = @tags_json,
            extra_json = @extra_json,
            updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (
            id, name, icon_emoji, owner_id, description, code,
            category, member_count, tags_json, extra_json
          ) VALUES (
            @id, @name, @icon_emoji, @owner_id, @description, @code,
            @category, @member_count, @tags_json, @extra_json
          );
        `);
      break;
    }

    case 'channels': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('server_id', sql.NVarChar(128), String(doc.serverId || ''))
        .input('name', sql.NVarChar(120), String(doc.name || 'genel').slice(0, 120))
        .input('type', sql.NVarChar(32), String(doc.type || 'text').slice(0, 32))
        .input('world', sql.NVarChar(64), doc.world ? String(doc.world).slice(0, 64) : null)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .query(`
          MERGE dbo.server_channels AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            name = @name, type = @type, world = @world, extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (id, server_id, name, type, world, extra_json)
          VALUES (@id, @server_id, @name, @type, @world, @extra_json);
        `);
      break;
    }

    case 'channel_messages': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('server_id', sql.NVarChar(128), doc.serverId || null)
        .input('channel_id', sql.NVarChar(128), String(doc.channelId || ''))
        .input('sender_uid', sql.NVarChar(128), String(doc.senderUid || ''))
        .input('sender_username', sql.NVarChar(100), doc.senderUsername || null)
        .input('text', sql.NVarChar(sql.MAX), doc.text != null ? String(doc.text) : '')
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('created_at', sql.DateTime2(3), toDateOrNull(doc.createdAt || doc.timestamp) || new Date())
        .query(`
          MERGE dbo.channel_messages AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET text = @text, extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (
            id, server_id, channel_id, sender_uid, sender_username, text, extra_json, created_at
          ) VALUES (
            @id, @server_id, @channel_id, @sender_uid, @sender_username, @text, @extra_json, @created_at
          );
        `);
      break;
    }

    case 'server_members': {
      await req
        .input('id', sql.NVarChar(256), id)
        .input('server_id', sql.NVarChar(128), String(doc.serverId || ''))
        .input('user_id', sql.NVarChar(128), String(doc.userId || doc.uid || ''))
        .input('nickname', sql.NVarChar(100), doc.nickname || null)
        .input('role', sql.NVarChar(50), doc.role || null)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .query(`
          MERGE dbo.server_members AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            nickname = @nickname, role = @role, extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (id, server_id, user_id, nickname, role, extra_json)
          VALUES (@id, @server_id, @user_id, @nickname, @role, @extra_json);
        `);
      break;
    }

    case 'follows': {
      const followerId = String(doc.followerUid || doc.followerId || '');
      const followingId = String(doc.followingUid || doc.followingId || '');
      if (followerId && followingId) {
        await req
          .input('id', sql.NVarChar(256), id)
          .input('follower_id', sql.NVarChar(128), followerId)
          .input('following_id', sql.NVarChar(128), followingId)
          .input('extra_json', sql.NVarChar(sql.MAX), json)
          .query(`
            IF NOT EXISTS (SELECT 1 FROM dbo.follows WHERE id = @id OR (follower_id = @follower_id AND following_id = @following_id))
              INSERT INTO dbo.follows (id, follower_id, following_id, extra_json)
              VALUES (@id, @follower_id, @following_id, @extra_json);
          `);
      }
      break;
    }

    case 'blocks': {
      const blockerUid = String(doc.blockerUid || '');
      const blockedUid = String(doc.blockedUid || '');
      if (blockerUid && blockedUid) {
        await req
          .input('id', sql.NVarChar(256), id)
          .input('blocker_uid', sql.NVarChar(128), blockerUid)
          .input('blocked_uid', sql.NVarChar(128), blockedUid)
          .input('extra_json', sql.NVarChar(sql.MAX), json)
          .query(`
            IF NOT EXISTS (SELECT 1 FROM dbo.blocks WHERE id = @id OR (blocker_uid = @blocker_uid AND blocked_uid = @blocked_uid))
              INSERT INTO dbo.blocks (id, blocker_uid, blocked_uid, extra_json)
              VALUES (@id, @blocker_uid, @blocked_uid, @extra_json);
          `);
      }
      break;
    }

    case 'user_contacts': {
      const ownerUid = String(doc.ownerUid || '');
      const contactUid = String(doc.contactUid || '');
      if (ownerUid && contactUid) {
        await req
          .input('id', sql.NVarChar(256), id)
          .input('owner_uid', sql.NVarChar(128), ownerUid)
          .input('contact_uid', sql.NVarChar(128), contactUid)
          .input('extra_json', sql.NVarChar(sql.MAX), json)
          .query(`
            IF NOT EXISTS (SELECT 1 FROM dbo.user_contacts WHERE id = @id OR (owner_uid = @owner_uid AND contact_uid = @contact_uid))
              INSERT INTO dbo.user_contacts (id, owner_uid, contact_uid, extra_json)
              VALUES (@id, @owner_uid, @contact_uid, @extra_json);
          `);
      }
      break;
    }

    case 'likes': {
      const userId = String(doc.userUid || doc.userId || '');
      const postId = String(doc.postId || '');
      if (userId && postId) {
        await req
          .input('id', sql.NVarChar(256), id)
          .input('user_id', sql.NVarChar(128), userId)
          .input('post_id', sql.NVarChar(128), postId)
          .input('extra_json', sql.NVarChar(sql.MAX), json)
          .query(`
            IF NOT EXISTS (SELECT 1 FROM dbo.likes WHERE id = @id OR (user_id = @user_id AND post_id = @post_id))
              INSERT INTO dbo.likes (id, user_id, post_id, extra_json)
              VALUES (@id, @user_id, @post_id, @extra_json);
          `);
      }
      break;
    }

    case 'comments': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('post_id', sql.NVarChar(128), String(doc.postId || ''))
        .input('author_uid', sql.NVarChar(128), String(doc.authorUid || doc.userUid || ''))
        .input('username', sql.NVarChar(100), doc.username || null)
        .input('content', sql.NVarChar(sql.MAX), String(doc.content || doc.text || ''))
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('created_at', sql.DateTime2(3), toDateOrNull(doc.createdAt) || new Date())
        .query(`
          MERGE dbo.comments AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            content = @content, extra_json = @extra_json, updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (id, post_id, author_uid, username, content, extra_json, created_at)
          VALUES (@id, @post_id, @author_uid, @username, @content, @extra_json, @created_at);
        `);
      break;
    }

    case 'stories': {
      const created = toDateOrNull(doc.createdAt) || new Date();
      const expires = toDateOrNull(doc.expiresAt) || new Date(created.getTime() + 24 * 3600 * 1000);
      await req
        .input('id', sql.NVarChar(128), id)
        .input('author_uid', sql.NVarChar(128), String(doc.authorUid || ''))
        .input('author_name', sql.NVarChar(150), doc.authorName || null)
        .input('avatar_url', sql.NVarChar(1000), doc.avatarUrl || null)
        .input('text', sql.NVarChar(sql.MAX), doc.text || null)
        .input('image_url', sql.NVarChar(1000), doc.imageUrl || null)
        .input('viewer_uids_json', sql.NVarChar(sql.MAX), Array.isArray(doc.viewerUids) ? JSON.stringify(doc.viewerUids) : '[]')
        .input('expires_at', sql.DateTime2(3), expires)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('created_at', sql.DateTime2(3), created)
        .query(`
          MERGE dbo.stories AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            viewer_uids_json = @viewer_uids_json, extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (
            id, author_uid, author_name, avatar_url, text, image_url,
            viewer_uids_json, expires_at, extra_json, created_at
          ) VALUES (
            @id, @author_uid, @author_name, @avatar_url, @text, @image_url,
            @viewer_uids_json, @expires_at, @extra_json, @created_at
          );
        `);
      break;
    }

    case 'notifications': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('user_uid', sql.NVarChar(128), String(doc.userUid || doc.targetUid || ''))
        .input('type', sql.NVarChar(50), String(doc.type || 'general').slice(0, 50))
        .input('title', sql.NVarChar(255), doc.title ? String(doc.title).slice(0, 255) : null)
        .input('body', sql.NVarChar(sql.MAX), doc.body || doc.message || null)
        .input('is_read', sql.Bit, doc.isRead ? 1 : 0)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('created_at', sql.DateTime2(3), toDateOrNull(doc.createdAt) || new Date())
        .query(`
          MERGE dbo.notifications AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET is_read = @is_read, extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (id, user_uid, type, title, body, is_read, extra_json, created_at)
          VALUES (@id, @user_uid, @type, @title, @body, @is_read, @extra_json, @created_at);
        `);
      break;
    }

    case 'calls': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('caller_uid', sql.NVarChar(128), String(doc.callerUid || ''))
        .input('caller_name', sql.NVarChar(150), doc.callerName || null)
        .input('caller_avatar', sql.NVarChar(1000), doc.callerAvatar || null)
        .input('receiver_uid', sql.NVarChar(128), String(doc.receiverUid || ''))
        .input('call_type', sql.NVarChar(20), String(doc.callType || 'voice').slice(0, 20))
        .input('status', sql.NVarChar(32), String(doc.status || 'ringing').slice(0, 32))
        .input('offer_json', sql.NVarChar(sql.MAX), doc.offer ? JSON.stringify(doc.offer) : null)
        .input('answer_json', sql.NVarChar(sql.MAX), doc.answer ? JSON.stringify(doc.answer) : null)
        .input('caller_media_json', sql.NVarChar(sql.MAX), doc.callerMedia ? JSON.stringify(doc.callerMedia) : null)
        .input('answerer_media_json', sql.NVarChar(sql.MAX), doc.answererMedia ? JSON.stringify(doc.answererMedia) : null)
        .input('sfu_relay_json', sql.NVarChar(sql.MAX), doc.sfuRelay ? JSON.stringify(doc.sfuRelay) : null)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .input('accepted_at', sql.DateTime2(3), toDateOrNull(doc.acceptedAt))
        .input('ended_at', sql.DateTime2(3), toDateOrNull(doc.endedAt))
        .query(`
          MERGE dbo.calls AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            status = @status,
            offer_json = COALESCE(@offer_json, target.offer_json),
            answer_json = COALESCE(@answer_json, target.answer_json),
            caller_media_json = COALESCE(@caller_media_json, target.caller_media_json),
            answerer_media_json = COALESCE(@answerer_media_json, target.answerer_media_json),
            sfu_relay_json = COALESCE(@sfu_relay_json, target.sfu_relay_json),
            accepted_at = COALESCE(@accepted_at, target.accepted_at),
            ended_at = COALESCE(@ended_at, target.ended_at),
            extra_json = @extra_json,
            updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (
            id, caller_uid, caller_name, caller_avatar, receiver_uid, call_type, status,
            offer_json, answer_json, caller_media_json, answerer_media_json, sfu_relay_json,
            extra_json, accepted_at, ended_at
          ) VALUES (
            @id, @caller_uid, @caller_name, @caller_avatar, @receiver_uid, @call_type, @status,
            @offer_json, @answer_json, @caller_media_json, @answerer_media_json, @sfu_relay_json,
            @extra_json, @accepted_at, @ended_at
          );
        `);
      break;
    }

    case 'reports': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('reporter_uid', sql.NVarChar(128), doc.reporterUid || null)
        .input('target_uid', sql.NVarChar(128), doc.targetUid || null)
        .input('target_type', sql.NVarChar(50), doc.targetType || null)
        .input('target_id', sql.NVarChar(128), doc.targetId || null)
        .input('reason', sql.NVarChar(sql.MAX), doc.reason || null)
        .input('status', sql.NVarChar(32), String(doc.status || 'open').slice(0, 32))
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .query(`
          MERGE dbo.reports AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET status = @status, extra_json = @extra_json, updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (id, reporter_uid, target_uid, target_type, target_id, reason, status, extra_json)
          VALUES (@id, @reporter_uid, @target_uid, @target_type, @target_id, @reason, @status, @extra_json);
        `);
      break;
    }

    case 'announcements': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('title', sql.NVarChar(255), doc.title || null)
        .input('body', sql.NVarChar(sql.MAX), doc.body || doc.message || null)
        .input('is_active', sql.Bit, doc.isActive === false ? 0 : 1)
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .query(`
          MERGE dbo.announcements AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET
            title = @title, body = @body, is_active = @is_active, extra_json = @extra_json, updated_at = SYSUTCDATETIME()
          WHEN NOT MATCHED THEN INSERT (id, title, body, is_active, extra_json)
          VALUES (@id, @title, @body, @is_active, @extra_json);
        `);
      break;
    }

    case 'admin_audit_logs': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('actor_uid', sql.NVarChar(128), doc.actorUid || null)
        .input('action', sql.NVarChar(128), doc.action || null)
        .input('details_json', sql.NVarChar(sql.MAX), json)
        .query(`
          IF NOT EXISTS (SELECT 1 FROM dbo.admin_audit_logs WHERE id = @id)
            INSERT INTO dbo.admin_audit_logs (id, actor_uid, action, details_json)
            VALUES (@id, @actor_uid, @action, @details_json);
        `);
      break;
    }

    case 'marketplace': {
      await req
        .input('id', sql.NVarChar(128), id)
        .input('name', sql.NVarChar(150), String(doc.name || id).slice(0, 150))
        .input('item_type', sql.NVarChar(50), String(doc.type || doc.itemType || 'background').slice(0, 50))
        .input('price', sql.Decimal(10, 2), Number(doc.price || 0))
        .input('extra_json', sql.NVarChar(sql.MAX), json)
        .query(`
          MERGE dbo.marketplace_items AS target
          USING (SELECT @id AS id) AS src ON target.id = src.id
          WHEN MATCHED THEN UPDATE SET name = @name, item_type = @item_type, price = @price, extra_json = @extra_json
          WHEN NOT MATCHED THEN INSERT (id, name, item_type, price, extra_json)
          VALUES (@id, @name, @item_type, @price, @extra_json);
        `);
      break;
    }

    default:
      break;
  }
}

const RELATIONAL_DELETE_TABLE = {
  users: 'dbo.users',
  posts: 'dbo.posts',
  messages: 'dbo.messages',
  servers: 'dbo.servers',
  channels: 'dbo.server_channels',
  channel_messages: 'dbo.channel_messages',
  server_members: 'dbo.server_members',
  follows: 'dbo.follows',
  blocks: 'dbo.blocks',
  user_contacts: 'dbo.user_contacts',
  likes: 'dbo.likes',
  comments: 'dbo.comments',
  stories: 'dbo.stories',
  notifications: 'dbo.notifications',
  calls: 'dbo.calls',
  reports: 'dbo.reports',
  announcements: 'dbo.announcements',
  admin_audit_logs: 'dbo.admin_audit_logs',
  marketplace: 'dbo.marketplace_items',
};

// ---------------------------------------------------------------------------
// Genel Belge CRUD & Sorgu (FirestoreRest tam uyumlu MSSQL katmanı)
// ---------------------------------------------------------------------------

async function getDoc(collection, id) {
  const pool = await getPool();
  const sql = loadDriver();
  const res = await pool
    .request()
    .input('collection', sql.NVarChar(255), collection)
    .input('id', sql.NVarChar(255), id)
    .query(`
      SELECT data_json FROM dbo.app_documents
      WHERE collection_path = @collection AND doc_id = @id
    `);

  if (res.recordset.length === 0) return null;
  const parsed = safeJsonParse(res.recordset[0].data_json, {});
  return { ...parsed, id: parsed.id || id, _docId: id };
}

async function setDoc(collection, id, data, { merge = false } = {}) {
  const pool = await getPool();
  const sql = loadDriver();
  let finalDoc = { ...(data || {}) };

  if (merge) {
    const existing = await getDoc(collection, id);
    if (existing) {
      finalDoc = { ...existing, ...finalDoc };
    }
  }
  finalDoc.id = finalDoc.id || id;
  finalDoc._docId = id;
  const json = JSON.stringify(finalDoc);

  await pool
    .request()
    .input('collection', sql.NVarChar(255), collection)
    .input('id', sql.NVarChar(255), id)
    .input('data_json', sql.NVarChar(sql.MAX), json)
    .query(`
      MERGE dbo.app_documents AS target
      USING (SELECT @collection AS collection_path, @id AS doc_id) AS src
      ON target.collection_path = src.collection_path AND target.doc_id = src.doc_id
      WHEN MATCHED THEN UPDATE SET
        data_json = @data_json,
        updated_at = SYSUTCDATETIME()
      WHEN NOT MATCHED THEN INSERT (collection_path, doc_id, data_json)
      VALUES (@collection, @id, @data_json);
    `);

  try {
    await syncRelationalUpsert(pool, collection, id, finalDoc);
  } catch (err) {
    console.warn(`⚠️ MSSQL relational sync uyarısı (${collection}/${id}):`, err.message);
  }

  return finalDoc;
}

async function addDoc(collection, data) {
  const id = (data && data.id && String(data.id).trim()) || generateDocId();
  await setDoc(collection, id, data || {}, { merge: false });
  return id;
}

async function deleteDoc(collection, id) {
  const pool = await getPool();
  const sql = loadDriver();

  await pool
    .request()
    .input('collection', sql.NVarChar(255), collection)
    .input('id', sql.NVarChar(255), id)
    .query(`
      DELETE FROM dbo.app_documents
      WHERE collection_path = @collection AND doc_id = @id
    `);

  const table = RELATIONAL_DELETE_TABLE[collection];
  if (table) {
    try {
      await pool
        .request()
        .input('id', sql.NVarChar(256), id)
        .query(`DELETE FROM ${table} WHERE id = @id`);
    } catch (err) {
      console.warn(`⚠️ MSSQL relational delete uyarısı (${collection}/${id}):`, err.message);
    }
  }
}

async function incrementField(collection, id, field, by) {
  const existing = (await getDoc(collection, id)) || { id };
  const current = Number(existing[field] || 0);
  existing[field] = current + Number(by || 0);
  await setDoc(collection, id, existing, { merge: true });
  return existing[field];
}

function matchesFilter(doc, filter) {
  const [field, op, expected] = filter;
  const actual = doc[field];
  switch (op) {
    case '==':
      return actual === expected;
    case '<':
      return actual != null && actual < expected;
    case '<=':
      return actual != null && actual <= expected;
    case '>':
      return actual != null && actual > expected;
    case '>=':
      return actual != null && actual >= expected;
    case 'array-contains':
      return Array.isArray(actual) && actual.includes(expected);
    case 'in':
      return Array.isArray(expected) && expected.includes(actual);
    default:
      return true;
  }
}

async function queryCollection(collection, { where = [], orderBy = null, descending = false, limit = 100 } = {}) {
  const pool = await getPool();
  const sql = loadDriver();
  const safeLimit = Math.max(1, Math.min(500, Number(limit || 100)));

  const res = await pool
    .request()
    .input('collection', sql.NVarChar(255), collection)
    .query(`
      SELECT doc_id, data_json FROM dbo.app_documents
      WHERE collection_path = @collection
      ORDER BY updated_at DESC
    `);

  let docs = res.recordset.map((row) => {
    const parsed = safeJsonParse(row.data_json, {});
    return { ...parsed, id: parsed.id || row.doc_id, _docId: row.doc_id };
  });

  if (Array.isArray(where) && where.length > 0) {
    docs = docs.filter((doc) => where.every((f) => matchesFilter(doc, f)));
  }

  if (orderBy) {
    docs.sort((a, b) => {
      const av = a[orderBy];
      const bv = b[orderBy];
      if (av === bv) return 0;
      if (av == null) return descending ? 1 : -1;
      if (bv == null) return descending ? -1 : 1;
      const cmp = av < bv ? -1 : 1;
      return descending ? -cmp : cmp;
    });
  }

  return docs.slice(0, safeLimit);
}

// ---------------------------------------------------------------------------
// Birleşik MSSQL Arama (Kullanıcılar, Gönderiler, Sunucular, Kendi Mesajları)
// ---------------------------------------------------------------------------

async function searchAll(rawQuery, { uid = '', scope = 'all', limit = 25 } = {}) {
  const trimmed = String(rawQuery || '').trim();
  if (!trimmed) {
    return { users: [], posts: [], servers: [], messages: [] };
  }

  const tokens = searchTokens(trimmed);
  if (tokens.length === 0) {
    return { users: [], posts: [], servers: [], messages: [] };
  }

  const pool = await getPool();
  const sql = loadDriver();
  const safeLimit = Math.max(1, Math.min(50, Number(limit || 25)));
  const want = (name) => scope === 'all' || scope === name;
  const prefix = `${escapeLike(tokens[0])}%`;

  const out = { users: [], posts: [], servers: [], messages: [] };

  if (want('users')) {
    const request = pool
      .request()
      .input('uid', sql.NVarChar(128), uid || '')
      .input('prefix', sql.NVarChar(260), prefix)
      .input('lim', sql.Int, safeLimit);
    // E-postanın yalnızca yerel kısmı (@ öncesi) aranır; "gmail" gibi alan
    // adı aramaları herkesi listelemesin. Tam e-posta yazılırsa önek eşleşir.
    const emailLocal = "LEFT(email, CHARINDEX(N'@', email + N'@') - 1)";
    const match = tokenMatchClause(request, sql, tokens, ['username', 'full_name', emailLocal]);
    const looksLikeEmail = trimmed.indexOf('@') > 0;
    if (looksLikeEmail) {
      request.input('emailPrefix', sql.NVarChar(260), `${escapeLike(foldSearch(trimmed))}%`);
    }
    const emailClause = looksLikeEmail ? ` OR ${foldedColumn('email')} LIKE @emailPrefix` : '';
    const res = await request.query(`
        SELECT TOP (@lim) id, username, full_name, email, bio, profile_image_url,
               badge, is_verified, is_online, last_seen, extra_json
        FROM dbo.users
        WHERE id <> @uid
          AND ((${match})${emailClause})
        ORDER BY
          CASE
            WHEN ${foldedColumn('username')} LIKE @prefix THEN 0
            WHEN ${foldedColumn('full_name')} LIKE @prefix THEN 1
            ELSE 2
          END,
          is_online DESC,
          username ASC
      `);

    out.users = res.recordset.map((r) => {
      const extra = safeJsonParse(r.extra_json, {}) || {};
      return {
        ...extra,
        uid: r.id,
        id: r.id,
        username: r.username,
        fullName: r.full_name || r.username,
        email: r.email,
        bio: r.bio || '',
        profileImageUrl: r.profile_image_url,
        isVerified: Boolean(r.is_verified),
        isOnline: Boolean(r.is_online),
        lastSeen: r.last_seen ? r.last_seen.toISOString() : null,
      };
    });
  }

  if (want('posts')) {
    const request = pool.request().input('lim', sql.Int, safeLimit);
    const match = tokenMatchClause(request, sql, tokens, [
      'content',
      'tag',
      'author_username',
      'author_name',
    ]);
    const res = await request.query(`
        SELECT TOP (@lim) id, author_uid, author_username, author_name, author_avatar,
               content, tag, image_url, video_url, likes_count, comments_count,
               created_at, extra_json
        FROM dbo.posts
        WHERE is_deleted = 0
          AND ${match}
        ORDER BY created_at DESC
      `);

    out.posts = res.recordset.map((r) => {
      const extra = safeJsonParse(r.extra_json, {}) || {};
      return {
        ...extra,
        id: r.id,
        authorUid: r.author_uid,
        authorUsername: r.author_username || '',
        authorName: r.author_name || r.author_username || '',
        authorAvatar: r.author_avatar,
        content: r.content,
        tag: r.tag,
        imageUrl: r.image_url,
        videoUrl: r.video_url,
        likesCount: r.likes_count,
        commentsCount: r.comments_count,
        createdAt: r.created_at ? r.created_at.toISOString() : null,
      };
    });
  }

  if (want('servers')) {
    const request = pool
      .request()
      .input('prefix', sql.NVarChar(260), prefix)
      .input('lim', sql.Int, Math.min(safeLimit, 30));
    const match = tokenMatchClause(request, sql, tokens, [
      'name',
      'description',
      'code',
      'category',
      'tags_json',
    ]);
    const res = await request.query(`
        SELECT TOP (@lim) id, name, icon_emoji, owner_id, description, code,
               category, member_count, tags_json, extra_json
        FROM dbo.servers
        WHERE id NOT LIKE N'srv[_]topluyo[_]%'
          AND ${match}
        ORDER BY
          CASE WHEN ${foldedColumn('name')} LIKE @prefix THEN 0 ELSE 1 END,
          member_count DESC,
          name ASC
      `);

    out.servers = res.recordset.map((r) => {
      const extra = safeJsonParse(r.extra_json, {}) || {};
      return {
        ...extra,
        id: r.id,
        name: r.name,
        iconEmoji: r.icon_emoji || '#',
        ownerId: r.owner_id,
        description: r.description || '',
        code: r.code || '',
        category: r.category || 'Topluluk',
        memberCount: r.member_count || 1,
        tags: safeJsonParse(r.tags_json, []) || [],
      };
    });
  }

  // Not: Mesajlar ve bildirimler Firebase'de kaldığı için messages listesi boş döner.
  return out;
}

// ---------------------------------------------------------------------------
// Ödeme, Market, Envanter, Supporter ve Push Jetonları (server.js için)
// ---------------------------------------------------------------------------

async function getMarketplaceItem(itemId) {
  const pool = await getPool();
  const sql = loadDriver();
  const res = await pool
    .request()
    .input('id', sql.NVarChar(128), itemId)
    .query('SELECT id, name, item_type, price, extra_json FROM dbo.marketplace_items WHERE id = @id');
  if (res.recordset.length === 0) return null;
  const r = res.recordset[0];
  return {
    id: r.id,
    name: r.name,
    type: r.item_type,
    price: Number(r.price),
    extra: safeJsonParse(r.extra_json, {}),
  };
}

async function createPendingPayment(payment) {
  const pool = await getPool();
  const sql = loadDriver();
  await pool
    .request()
    .input('token', sql.NVarChar(255), payment.token)
    .input('payment_type', sql.NVarChar(32), payment.type || 'supporter')
    .input('user_id', sql.NVarChar(128), payment.userId)
    .input('plan_id', sql.NVarChar(50), payment.planId || null)
    .input('plan_name', sql.NVarChar(150), payment.planName || null)
    .input('item_id', sql.NVarChar(128), payment.itemId || null)
    .input('item_name', sql.NVarChar(150), payment.itemName || null)
    .input('item_type', sql.NVarChar(50), payment.itemType || null)
    .input('price', sql.Decimal(10, 2), Number(payment.price))
    .input('conversation_id', sql.NVarChar(255), payment.conversationId || null)
    .query(`
      MERGE dbo.payments AS target
      USING (SELECT @token AS token) AS src ON target.token = src.token
      WHEN NOT MATCHED THEN INSERT (
        token, payment_type, user_id, plan_id, plan_name,
        item_id, item_name, item_type, price, conversation_id, status
      ) VALUES (
        @token, @payment_type, @user_id, @plan_id, @plan_name,
        @item_id, @item_name, @item_type, @price, @conversation_id, N'pending'
      );
    `);
}

async function completePaymentAndGrant(token, paymentId) {
  const pool = await getPool();
  const sql = loadDriver();

  const tx = new sql.Transaction(pool);
  await tx.begin();
  try {
    const selectRes = await new sql.Request(tx)
      .input('token', sql.NVarChar(255), token)
      .query('SELECT * FROM dbo.payments WITH (UPDLOCK, ROWLOCK) WHERE token = @token');

    if (selectRes.recordset.length === 0) {
      await tx.commit();
      return null;
    }

    const row = selectRes.recordset[0];
    if (row.status === 'success') {
      await tx.commit();
      return row;
    }

    if (row.payment_type === 'market_item' && row.item_id) {
      const invId = `${row.user_id}_${row.item_id}`;
      await new sql.Request(tx)
        .input('id', sql.NVarChar(256), invId)
        .input('user_id', sql.NVarChar(128), row.user_id)
        .input('item_id', sql.NVarChar(128), row.item_id)
        .input('item_type', sql.NVarChar(50), row.item_type || 'background')
        .input('token', sql.NVarChar(255), token)
        .query(`
          MERGE dbo.user_inventory AS target
          USING (SELECT @user_id AS user_id, @item_id AS item_id) AS src
          ON target.user_id = src.user_id AND target.item_id = src.item_id
          WHEN MATCHED THEN UPDATE SET
            payment_token = @token, is_free = 0
          WHEN NOT MATCHED THEN INSERT (
            id, user_id, item_id, item_type, equipped, is_free, payment_token
          ) VALUES (
            @id, @user_id, @item_id, @item_type, 0, 0, @token
          );
        `);
    } else {
      await new sql.Request(tx)
        .input('user_id', sql.NVarChar(128), row.user_id)
        .input('plan_id', sql.NVarChar(50), row.plan_id || 'onetime')
        .query(`
          UPDATE dbo.users
          SET
            badge = CASE
              WHEN badge IS NULL OR badge = N'' THEN N'SUPPORTER'
              WHEN CHARINDEX(N'SUPPORTER', badge) = 0 THEN badge + N',SUPPORTER'
              ELSE badge
            END,
            supporter_since = COALESCE(supporter_since, SYSUTCDATETIME()),
            supporter_plan = @plan_id,
            updated_at = SYSUTCDATETIME()
          WHERE id = @user_id
        `);
    }

    await new sql.Request(tx)
      .input('token', sql.NVarChar(255), token)
      .input('payment_id', sql.NVarChar(255), paymentId || null)
      .query(`
        UPDATE dbo.payments
        SET status = N'success', payment_id = @payment_id, completed_at = SYSUTCDATETIME()
        WHERE token = @token
      `);

    await tx.commit();
    return row;
  } catch (err) {
    await tx.rollback();
    throw err;
  }
}

async function failPayment(token, errorMessage) {
  const pool = await getPool();
  const sql = loadDriver();
  await pool
    .request()
    .input('token', sql.NVarChar(255), token)
    .input('err', sql.NVarChar(sql.MAX), errorMessage || null)
    .query(`
      UPDATE dbo.payments
      SET status = N'failed', error_message = @err, failed_at = SYSUTCDATETIME()
      WHERE token = @token
    `);
}

async function getSupporterStatus(userId) {
  const pool = await getPool();
  const sql = loadDriver();
  const res = await pool
    .request()
    .input('user_id', sql.NVarChar(128), userId)
    .query('SELECT badge, supporter_since, supporter_plan FROM dbo.users WHERE id = @user_id');

  if (res.recordset.length === 0) {
    return { isSupporter: false, supporterSince: null, supporterPlan: null };
  }
  const r = res.recordset[0];
  return {
    isSupporter: String(r.badge || '').includes('SUPPORTER'),
    supporterSince: r.supporter_since ? r.supporter_since.toISOString() : null,
    supporterPlan: r.supporter_plan || null,
  };
}

async function saveUserPushToken(userId, token) {
  const pool = await getPool();
  const sql = loadDriver();
  await pool
    .request()
    .input('user_id', sql.NVarChar(128), userId)
    .input('token', sql.NVarChar(512), token)
    .query(`
      MERGE dbo.push_tokens AS target
      USING (SELECT @user_id AS user_id, @token AS token) AS src
      ON target.user_id = src.user_id AND target.token = src.token
      WHEN MATCHED THEN UPDATE SET updated_at = SYSUTCDATETIME()
      WHEN NOT MATCHED THEN INSERT (user_id, token) VALUES (@user_id, @token);
    `);
}

async function getUserPushTokens(userId) {
  const pool = await getPool();
  const sql = loadDriver();
  const res = await pool
    .request()
    .input('user_id', sql.NVarChar(128), userId)
    .query('SELECT TOP 20 token FROM dbo.push_tokens WHERE user_id = @user_id ORDER BY updated_at DESC');
  return res.recordset.map((r) => r.token).filter((t) => typeof t === 'string' && t.trim().length > 20);
}

async function removeInvalidPushTokens(userId, invalidTokens) {
  if (!Array.isArray(invalidTokens) || invalidTokens.length === 0) return;
  const pool = await getPool();
  const sql = loadDriver();
  for (const token of invalidTokens) {
    await pool
      .request()
      .input('user_id', sql.NVarChar(128), userId)
      .input('token', sql.NVarChar(512), token)
      .query('DELETE FROM dbo.push_tokens WHERE user_id = @user_id AND token = @token');
  }
}

module.exports = {
  escapeLike,
  normalizeTr,
  foldSearch,
  searchTokens,
  foldedColumn,
  getDoc,
  setDoc,
  addDoc,
  deleteDoc,
  incrementField,
  queryCollection,
  searchAll,
  getMarketplaceItem,
  createPendingPayment,
  completePaymentAndGrant,
  failPayment,
  getSupporterStatus,
  saveUserPushToken,
  getUserPushTokens,
  removeInvalidPushTokens,
};
