-- ============================================================================
-- GHOST CHAT - Microsoft SQL Server (MSSQL / T-SQL) Veritabanı Şeması
-- SQL Server 2019+ ve Azure SQL Database ile tam uyumludur.
-- ============================================================================

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Kullanıcılar
IF OBJECT_ID(N'dbo.users', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.users (
        id                NVARCHAR(128)  NOT NULL PRIMARY KEY, -- Firebase UID
        username          NVARCHAR(100)  NOT NULL,
        username_lower    NVARCHAR(100)  NOT NULL,
        email             NVARCHAR(255)  NOT NULL,
        full_name         NVARCHAR(150)  NULL,
        full_name_lower   NVARCHAR(150)  NULL,
        bio               NVARCHAR(MAX)  NULL,
        profile_image_url NVARCHAR(1000) NULL,
        badge             NVARCHAR(255)  NULL,
        supporter_plan    NVARCHAR(50)   NULL,
        supporter_since   DATETIME2(3)   NULL,
        followers_count   INT            NOT NULL CONSTRAINT DF_users_followers DEFAULT (0),
        following_count   INT            NOT NULL CONSTRAINT DF_users_following DEFAULT (0),
        posts_count       INT            NOT NULL CONSTRAINT DF_users_posts DEFAULT (0),
        is_verified       BIT            NOT NULL CONSTRAINT DF_users_verified DEFAULT (0),
        is_private        BIT            NOT NULL CONSTRAINT DF_users_private DEFAULT (0),
        is_online         BIT            NOT NULL CONSTRAINT DF_users_online DEFAULT (0),
        last_seen         DATETIME2(3)   NULL,
        extra_json        NVARCHAR(MAX)  NULL,
        created_at        DATETIME2(3)   NOT NULL CONSTRAINT DF_users_created DEFAULT (SYSUTCDATETIME()),
        updated_at        DATETIME2(3)   NOT NULL CONSTRAINT DF_users_updated DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_users_username_lower ON dbo.users (username_lower);
    CREATE INDEX IX_users_fullname_lower ON dbo.users (full_name_lower);
    CREATE INDEX IX_users_email ON dbo.users (email);
END
GO

-- 2. Gönderiler
IF OBJECT_ID(N'dbo.posts', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.posts (
        id              NVARCHAR(128)  NOT NULL PRIMARY KEY,
        author_uid      NVARCHAR(128)  NOT NULL,
        author_username NVARCHAR(100)  NULL,
        author_name     NVARCHAR(150)  NULL,
        author_avatar   NVARCHAR(1000) NULL,
        content         NVARCHAR(MAX)  NOT NULL,
        tag             NVARCHAR(100)  NULL,
        image_url       NVARCHAR(1000) NULL,
        video_url       NVARCHAR(1000) NULL,
        image_urls_json NVARCHAR(MAX)  NULL,
        likes_count     INT            NOT NULL CONSTRAINT DF_posts_likes DEFAULT (0),
        comments_count  INT            NOT NULL CONSTRAINT DF_posts_comments DEFAULT (0),
        shares_count    INT            NOT NULL CONSTRAINT DF_posts_shares DEFAULT (0),
        is_deleted      BIT            NOT NULL CONSTRAINT DF_posts_deleted DEFAULT (0),
        extra_json      NVARCHAR(MAX)  NULL,
        created_at      DATETIME2(3)   NOT NULL CONSTRAINT DF_posts_created DEFAULT (SYSUTCDATETIME()),
        updated_at      DATETIME2(3)   NOT NULL CONSTRAINT DF_posts_updated DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_posts_author_created ON dbo.posts (author_uid, created_at DESC);
    CREATE INDEX IX_posts_created ON dbo.posts (created_at DESC);
    CREATE INDEX IX_posts_tag ON dbo.posts (tag);
END
GO

-- 3. Takip İlişkileri
IF OBJECT_ID(N'dbo.follows', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.follows (
        id           NVARCHAR(256) NOT NULL PRIMARY KEY,
        follower_id  NVARCHAR(128) NOT NULL,
        following_id NVARCHAR(128) NOT NULL,
        extra_json   NVARCHAR(MAX) NULL,
        created_at   DATETIME2(3)  NOT NULL CONSTRAINT DF_follows_created DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_follows_pair UNIQUE (follower_id, following_id)
    );
    CREATE INDEX IX_follows_follower ON dbo.follows (follower_id);
    CREATE INDEX IX_follows_following ON dbo.follows (following_id);
END
GO

-- 4. Engellenen Kullanıcılar
IF OBJECT_ID(N'dbo.blocks', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.blocks (
        id          NVARCHAR(256) NOT NULL PRIMARY KEY,
        blocker_uid NVARCHAR(128) NOT NULL,
        blocked_uid NVARCHAR(128) NOT NULL,
        extra_json  NVARCHAR(MAX) NULL,
        created_at  DATETIME2(3)  NOT NULL CONSTRAINT DF_blocks_created DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_blocks_pair UNIQUE (blocker_uid, blocked_uid)
    );
    CREATE INDEX IX_blocks_blocker ON dbo.blocks (blocker_uid);
END
GO

-- 5. Kişiler (User Contacts)
IF OBJECT_ID(N'dbo.user_contacts', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.user_contacts (
        id          NVARCHAR(256) NOT NULL PRIMARY KEY,
        owner_uid   NVARCHAR(128) NOT NULL,
        contact_uid NVARCHAR(128) NOT NULL,
        extra_json  NVARCHAR(MAX) NULL,
        created_at  DATETIME2(3)  NOT NULL CONSTRAINT DF_user_contacts_created DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_user_contacts_pair UNIQUE (owner_uid, contact_uid)
    );
    CREATE INDEX IX_user_contacts_owner ON dbo.user_contacts (owner_uid);
END
GO

-- 6. Beğeniler
IF OBJECT_ID(N'dbo.likes', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.likes (
        id         NVARCHAR(256) NOT NULL PRIMARY KEY,
        user_id    NVARCHAR(128) NOT NULL,
        post_id    NVARCHAR(128) NOT NULL,
        extra_json NVARCHAR(MAX) NULL,
        created_at DATETIME2(3)  NOT NULL CONSTRAINT DF_likes_created DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_likes_pair UNIQUE (user_id, post_id)
    );
    CREATE INDEX IX_likes_post ON dbo.likes (post_id);
    CREATE INDEX IX_likes_user ON dbo.likes (user_id);
END
GO

-- 7. Yorumlar
IF OBJECT_ID(N'dbo.comments', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.comments (
        id                NVARCHAR(128) NOT NULL PRIMARY KEY,
        post_id           NVARCHAR(128) NOT NULL,
        author_uid        NVARCHAR(128) NOT NULL,
        username          NVARCHAR(100) NULL,
        content           NVARCHAR(MAX) NOT NULL,
        likes_count       INT           NOT NULL CONSTRAINT DF_comments_likes DEFAULT (0),
        parent_comment_id NVARCHAR(128) NULL,
        is_deleted        BIT           NOT NULL CONSTRAINT DF_comments_deleted DEFAULT (0),
        extra_json        NVARCHAR(MAX) NULL,
        created_at        DATETIME2(3)  NOT NULL CONSTRAINT DF_comments_created DEFAULT (SYSUTCDATETIME()),
        updated_at        DATETIME2(3)  NOT NULL CONSTRAINT DF_comments_updated DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_comments_post_created ON dbo.comments (post_id, created_at);
    CREATE INDEX IX_comments_parent ON dbo.comments (parent_comment_id);
END
GO

-- 8. Hikayeler (24 saat)
IF OBJECT_ID(N'dbo.stories', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.stories (
        id               NVARCHAR(128)  NOT NULL PRIMARY KEY,
        author_uid       NVARCHAR(128)  NOT NULL,
        author_name      NVARCHAR(150)  NULL,
        avatar_url       NVARCHAR(1000) NULL,
        text             NVARCHAR(MAX)  NULL,
        image_url        NVARCHAR(1000) NULL,
        views_count      INT            NOT NULL CONSTRAINT DF_stories_views DEFAULT (0),
        viewer_uids_json NVARCHAR(MAX)  NULL,
        expires_at       DATETIME2(3)   NOT NULL,
        extra_json       NVARCHAR(MAX)  NULL,
        created_at       DATETIME2(3)   NOT NULL CONSTRAINT DF_stories_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_stories_author_expires ON dbo.stories (author_uid, expires_at);
    CREATE INDEX IX_stories_expires ON dbo.stories (expires_at);
END
GO

-- 9. Hikaye Görüntülemeleri
IF OBJECT_ID(N'dbo.story_views', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.story_views (
        id        BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        story_id  NVARCHAR(128)        NOT NULL,
        viewer_id NVARCHAR(128)        NOT NULL,
        viewed_at DATETIME2(3)         NOT NULL CONSTRAINT DF_story_views_at DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_story_views_pair UNIQUE (story_id, viewer_id)
    );
    CREATE INDEX IX_story_views_story ON dbo.story_views (story_id);
END
GO

-- 10. Bildirimler
IF OBJECT_ID(N'dbo.notifications', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.notifications (
        id         NVARCHAR(128) NOT NULL PRIMARY KEY,
        user_uid   NVARCHAR(128) NOT NULL,
        type       NVARCHAR(50)  NOT NULL,
        title      NVARCHAR(255) NULL,
        body       NVARCHAR(MAX) NULL,
        data_json  NVARCHAR(MAX) NULL,
        is_read    BIT           NOT NULL CONSTRAINT DF_notifications_read DEFAULT (0),
        extra_json NVARCHAR(MAX) NULL,
        created_at DATETIME2(3)  NOT NULL CONSTRAINT DF_notifications_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_notifications_user_created ON dbo.notifications (user_uid, created_at DESC);
    CREATE INDEX IX_notifications_user_read ON dbo.notifications (user_uid, is_read);
END
GO

-- 11. Sohbet Odaları ve Katılımcılar
IF OBJECT_ID(N'dbo.chat_rooms', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.chat_rooms (
        id         NVARCHAR(128) NOT NULL PRIMARY KEY,
        name       NVARCHAR(255) NULL,
        is_group   BIT           NOT NULL CONSTRAINT DF_chat_rooms_group DEFAULT (0),
        created_by NVARCHAR(128) NOT NULL,
        extra_json NVARCHAR(MAX) NULL,
        created_at DATETIME2(3)  NOT NULL CONSTRAINT DF_chat_rooms_created DEFAULT (SYSUTCDATETIME()),
        updated_at DATETIME2(3)  NOT NULL CONSTRAINT DF_chat_rooms_updated DEFAULT (SYSUTCDATETIME())
    );
END
GO

IF OBJECT_ID(N'dbo.chat_participants', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.chat_participants (
        id        BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        room_id   NVARCHAR(128)        NOT NULL,
        user_id   NVARCHAR(128)        NOT NULL,
        role      NVARCHAR(20)         NOT NULL CONSTRAINT DF_chat_participants_role DEFAULT (N'member'),
        joined_at DATETIME2(3)         NOT NULL CONSTRAINT DF_chat_participants_joined DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_chat_participants UNIQUE (room_id, user_id),
        CONSTRAINT CK_chat_participants_role CHECK (role IN (N'admin', N'member'))
    );
    CREATE INDEX IX_chat_participants_room ON dbo.chat_participants (room_id);
    CREATE INDEX IX_chat_participants_user ON dbo.chat_participants (user_id);
END
GO

-- 12. Bire Bir Mesajlar (DM)
IF OBJECT_ID(N'dbo.messages', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.messages (
        id           NVARCHAR(128) NOT NULL PRIMARY KEY,
        chat_id      NVARCHAR(256) NOT NULL,
        sender_uid   NVARCHAR(128) NOT NULL,
        receiver_uid NVARCHAR(128) NOT NULL,
        text         NVARCHAR(MAX) NULL,
        is_encrypted BIT           NOT NULL CONSTRAINT DF_messages_enc DEFAULT (0),
        is_read      BIT           NOT NULL CONSTRAINT DF_messages_read DEFAULT (0),
        extra_json   NVARCHAR(MAX) NULL,
        created_at   DATETIME2(3)  NOT NULL CONSTRAINT DF_messages_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_messages_chat_created ON dbo.messages (chat_id, created_at DESC);
    CREATE INDEX IX_messages_chat_read ON dbo.messages (chat_id, is_read);
    CREATE INDEX IX_messages_participants ON dbo.messages (sender_uid, receiver_uid, is_read);
END
GO

-- 13. Sunucular, Kanallar, Üyeler ve Kanal Mesajları
IF OBJECT_ID(N'dbo.servers', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.servers (
        id           NVARCHAR(128)  NOT NULL PRIMARY KEY,
        name         NVARCHAR(150)  NOT NULL,
        icon_emoji   NVARCHAR(32)   NULL,
        owner_id     NVARCHAR(128)  NOT NULL,
        description  NVARCHAR(1000) NULL,
        code         NVARCHAR(64)   NULL,
        category     NVARCHAR(64)   NULL,
        member_count INT            NOT NULL CONSTRAINT DF_servers_members DEFAULT (1),
        tags_json    NVARCHAR(MAX)  NULL,
        extra_json   NVARCHAR(MAX)  NULL,
        created_at   DATETIME2(3)   NOT NULL CONSTRAINT DF_servers_created DEFAULT (SYSUTCDATETIME()),
        updated_at   DATETIME2(3)   NOT NULL CONSTRAINT DF_servers_updated DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_servers_name ON dbo.servers (name);
    CREATE INDEX IX_servers_code ON dbo.servers (code);
    CREATE INDEX IX_servers_category ON dbo.servers (category);
END
GO

IF OBJECT_ID(N'dbo.server_channels', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.server_channels (
        id         NVARCHAR(128) NOT NULL PRIMARY KEY,
        server_id  NVARCHAR(128) NOT NULL,
        name       NVARCHAR(120) NOT NULL,
        type       NVARCHAR(32)  NOT NULL CONSTRAINT DF_server_channels_type DEFAULT (N'text'),
        world      NVARCHAR(64)  NULL,
        extra_json NVARCHAR(MAX) NULL,
        created_at DATETIME2(3)  NOT NULL CONSTRAINT DF_server_channels_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_server_channels_server ON dbo.server_channels (server_id);
END
GO

IF OBJECT_ID(N'dbo.server_members', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.server_members (
        id         NVARCHAR(256) NOT NULL PRIMARY KEY,
        server_id  NVARCHAR(128) NOT NULL,
        user_id    NVARCHAR(128) NOT NULL,
        nickname   NVARCHAR(100) NULL,
        role       NVARCHAR(50)  NULL,
        extra_json NVARCHAR(MAX) NULL,
        joined_at  DATETIME2(3)  NOT NULL CONSTRAINT DF_server_members_joined DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_server_members UNIQUE (server_id, user_id)
    );
    CREATE INDEX IX_server_members_server ON dbo.server_members (server_id);
    CREATE INDEX IX_server_members_user ON dbo.server_members (user_id);
END
GO

IF OBJECT_ID(N'dbo.channel_messages', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.channel_messages (
        id              NVARCHAR(128) NOT NULL PRIMARY KEY,
        server_id       NVARCHAR(128) NULL,
        channel_id      NVARCHAR(128) NOT NULL,
        sender_uid      NVARCHAR(128) NOT NULL,
        sender_username NVARCHAR(100) NULL,
        text            NVARCHAR(MAX) NULL,
        extra_json      NVARCHAR(MAX) NULL,
        created_at      DATETIME2(3)  NOT NULL CONSTRAINT DF_channel_messages_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_channel_messages_channel_created ON dbo.channel_messages (channel_id, created_at DESC);
END
GO

-- 14. Sesli / Görüntülü Aramalar ve Sinyalleşme
IF OBJECT_ID(N'dbo.calls', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.calls (
        id                  NVARCHAR(128)  NOT NULL PRIMARY KEY,
        caller_uid          NVARCHAR(128)  NOT NULL,
        caller_name         NVARCHAR(150)  NULL,
        caller_avatar       NVARCHAR(1000) NULL,
        receiver_uid        NVARCHAR(128)  NOT NULL,
        call_type           NVARCHAR(20)   NOT NULL CONSTRAINT DF_calls_type DEFAULT (N'voice'),
        status              NVARCHAR(32)   NOT NULL CONSTRAINT DF_calls_status DEFAULT (N'ringing'),
        offer_json          NVARCHAR(MAX)  NULL,
        answer_json         NVARCHAR(MAX)  NULL,
        caller_media_json   NVARCHAR(MAX)  NULL,
        answerer_media_json NVARCHAR(MAX)  NULL,
        sfu_relay_json      NVARCHAR(MAX)  NULL,
        extra_json          NVARCHAR(MAX)  NULL,
        accepted_at         DATETIME2(3)   NULL,
        ended_at            DATETIME2(3)   NULL,
        created_at          DATETIME2(3)   NOT NULL CONSTRAINT DF_calls_created DEFAULT (SYSUTCDATETIME()),
        updated_at          DATETIME2(3)   NOT NULL CONSTRAINT DF_calls_updated DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_calls_receiver_status ON dbo.calls (receiver_uid, status, created_at DESC);
    CREATE INDEX IX_calls_caller_status ON dbo.calls (caller_uid, status);
END
GO

IF OBJECT_ID(N'dbo.call_ice_candidates', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.call_ice_candidates (
        id             NVARCHAR(128) NOT NULL PRIMARY KEY,
        call_id        NVARCHAR(128) NOT NULL,
        role           NVARCHAR(20)  NOT NULL, -- caller | answerer
        candidate_json NVARCHAR(MAX) NOT NULL,
        created_at     DATETIME2(3)  NOT NULL CONSTRAINT DF_call_ice_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_call_ice_call_role ON dbo.call_ice_candidates (call_id, role, created_at);
END
GO

-- 15. Hashtag'ler
IF OBJECT_ID(N'dbo.hashtags', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.hashtags (
        id          INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        tag         NVARCHAR(100)     NOT NULL UNIQUE,
        posts_count INT               NOT NULL CONSTRAINT DF_hashtags_count DEFAULT (0),
        created_at  DATETIME2(3)      NOT NULL CONSTRAINT DF_hashtags_created DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_hashtags_posts_count ON dbo.hashtags (posts_count DESC);
END
GO

IF OBJECT_ID(N'dbo.post_hashtags', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.post_hashtags (
        post_id    NVARCHAR(128) NOT NULL,
        hashtag_id INT           NOT NULL,
        CONSTRAINT PK_post_hashtags PRIMARY KEY (post_id, hashtag_id)
    );
END
GO

-- 16. Market, Ödemeler ve Envanter
IF OBJECT_ID(N'dbo.marketplace_items', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.marketplace_items (
        id         NVARCHAR(128)  NOT NULL PRIMARY KEY,
        name       NVARCHAR(150)  NOT NULL,
        item_type  NVARCHAR(50)   NOT NULL CONSTRAINT DF_market_type DEFAULT (N'background'),
        price      DECIMAL(10, 2) NOT NULL CONSTRAINT DF_market_price DEFAULT (0),
        extra_json NVARCHAR(MAX)  NULL,
        created_at DATETIME2(3)   NOT NULL CONSTRAINT DF_market_created DEFAULT (SYSUTCDATETIME())
    );
END
GO

IF OBJECT_ID(N'dbo.payments', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.payments (
        token           NVARCHAR(255)  NOT NULL PRIMARY KEY,
        payment_type    NVARCHAR(32)   NOT NULL, -- supporter | market_item
        user_id         NVARCHAR(128)  NOT NULL,
        plan_id         NVARCHAR(50)   NULL,
        plan_name       NVARCHAR(150)  NULL,
        item_id         NVARCHAR(128)  NULL,
        item_name       NVARCHAR(150)  NULL,
        item_type       NVARCHAR(50)   NULL,
        price           DECIMAL(10, 2) NOT NULL,
        conversation_id NVARCHAR(255)  NULL,
        status          NVARCHAR(32)   NOT NULL CONSTRAINT DF_payments_status DEFAULT (N'pending'),
        payment_id      NVARCHAR(255)  NULL,
        error_message   NVARCHAR(MAX)  NULL,
        created_at      DATETIME2(3)   NOT NULL CONSTRAINT DF_payments_created DEFAULT (SYSUTCDATETIME()),
        completed_at    DATETIME2(3)   NULL,
        failed_at       DATETIME2(3)   NULL
    );
    CREATE INDEX IX_payments_user ON dbo.payments (user_id, created_at DESC);
END
GO

IF OBJECT_ID(N'dbo.user_inventory', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.user_inventory (
        id            NVARCHAR(256) NOT NULL PRIMARY KEY,
        user_id       NVARCHAR(128) NOT NULL,
        item_id       NVARCHAR(128) NOT NULL,
        item_type     NVARCHAR(50)  NOT NULL CONSTRAINT DF_inventory_type DEFAULT (N'background'),
        equipped      BIT           NOT NULL CONSTRAINT DF_inventory_equipped DEFAULT (0),
        is_free       BIT           NOT NULL CONSTRAINT DF_inventory_free DEFAULT (0),
        payment_token NVARCHAR(255) NULL,
        extra_json    NVARCHAR(MAX) NULL,
        purchased_at  DATETIME2(3)  NOT NULL CONSTRAINT DF_inventory_purchased DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_user_inventory UNIQUE (user_id, item_id)
    );
    CREATE INDEX IX_user_inventory_user ON dbo.user_inventory (user_id);
END
GO

-- 17. Push Bildirim Jetonları (FCM)
IF OBJECT_ID(N'dbo.push_tokens', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.push_tokens (
        id         BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        user_id    NVARCHAR(128)        NOT NULL,
        token      NVARCHAR(512)        NOT NULL,
        created_at DATETIME2(3)         NOT NULL CONSTRAINT DF_push_tokens_created DEFAULT (SYSUTCDATETIME()),
        updated_at DATETIME2(3)         NOT NULL CONSTRAINT DF_push_tokens_updated DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_push_tokens_user_token UNIQUE (user_id, token)
    );
    CREATE INDEX IX_push_tokens_user ON dbo.push_tokens (user_id);
END
GO

-- 18. Moderasyon, Duyurular ve Denetim Kayıtları
IF OBJECT_ID(N'dbo.reports', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.reports (
        id           NVARCHAR(128) NOT NULL PRIMARY KEY,
        reporter_uid NVARCHAR(128) NULL,
        target_uid   NVARCHAR(128) NULL,
        target_type  NVARCHAR(50)  NULL,
        target_id    NVARCHAR(128) NULL,
        reason       NVARCHAR(MAX) NULL,
        status       NVARCHAR(32)  NOT NULL CONSTRAINT DF_reports_status DEFAULT (N'open'),
        extra_json   NVARCHAR(MAX) NULL,
        created_at   DATETIME2(3)  NOT NULL CONSTRAINT DF_reports_created DEFAULT (SYSUTCDATETIME()),
        updated_at   DATETIME2(3)  NOT NULL CONSTRAINT DF_reports_updated DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_reports_status ON dbo.reports (status, created_at DESC);
END
GO

IF OBJECT_ID(N'dbo.announcements', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.announcements (
        id         NVARCHAR(128) NOT NULL PRIMARY KEY,
        title      NVARCHAR(255) NULL,
        body       NVARCHAR(MAX) NULL,
        is_active  BIT           NOT NULL CONSTRAINT DF_announcements_active DEFAULT (1),
        extra_json NVARCHAR(MAX) NULL,
        created_at DATETIME2(3)  NOT NULL CONSTRAINT DF_announcements_created DEFAULT (SYSUTCDATETIME()),
        updated_at DATETIME2(3)  NOT NULL CONSTRAINT DF_announcements_updated DEFAULT (SYSUTCDATETIME())
    );
END
GO

IF OBJECT_ID(N'dbo.admin_audit_logs', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.admin_audit_logs (
        id           NVARCHAR(128) NOT NULL PRIMARY KEY,
        actor_uid    NVARCHAR(128) NULL,
        action       NVARCHAR(128) NULL,
        details_json NVARCHAR(MAX) NULL,
        created_at   DATETIME2(3)  NOT NULL CONSTRAINT DF_audit_created DEFAULT (SYSUTCDATETIME())
    );
END
GO

-- 19. Dinamik / Alt Koleksiyon Belgeleri (Grup DM, Etkinlikler, Klasörler, Botlar vb.)
IF OBJECT_ID(N'dbo.app_documents', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.app_documents (
        collection_path NVARCHAR(255) NOT NULL,
        doc_id          NVARCHAR(255) NOT NULL,
        data_json       NVARCHAR(MAX) NOT NULL,
        created_at      DATETIME2(3)  NOT NULL CONSTRAINT DF_app_documents_created DEFAULT (SYSUTCDATETIME()),
        updated_at      DATETIME2(3)  NOT NULL CONSTRAINT DF_app_documents_updated DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_app_documents PRIMARY KEY (collection_path, doc_id)
    );
    CREATE INDEX IX_app_documents_collection_updated ON dbo.app_documents (collection_path, updated_at DESC);
END
GO

-- 20. 6698 Sayılı KVKK Açık Rıza ve Aydınlatma Onay Kayıtları
IF OBJECT_ID(N'dbo.kvkk_consents', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.kvkk_consents (
        id                      BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        user_id                 NVARCHAR(128)        NOT NULL,
        disclosure_version      NVARCHAR(32)         NOT NULL,
        disclosure_acknowledged BIT                  NOT NULL CONSTRAINT DF_kvkk_disc DEFAULT (0),
        marketing_consent       BIT                  NOT NULL CONSTRAINT DF_kvkk_mkt DEFAULT (0),
        analytics_consent       BIT                  NOT NULL CONSTRAINT DF_kvkk_ana DEFAULT (0),
        cross_border_consent    BIT                  NOT NULL CONSTRAINT DF_kvkk_xb DEFAULT (0),
        ip_address              NVARCHAR(64)         NULL,
        recorded_at             DATETIME2(3)         NOT NULL CONSTRAINT DF_kvkk_rec DEFAULT (SYSUTCDATETIME())
    );
    CREATE INDEX IX_kvkk_consents_user ON dbo.kvkk_consents (user_id, recorded_at DESC);
END
GO

-- 21. KVKK Madde 11 Başvuru ve Veri Silme/Erişim Talepleri
IF OBJECT_ID(N'dbo.kvkk_requests', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.kvkk_requests (
        id           NVARCHAR(128) NOT NULL PRIMARY KEY,
        user_id      NVARCHAR(128) NOT NULL,
        request_type NVARCHAR(40)  NOT NULL,
        details      NVARCHAR(MAX) NULL,
        status       NVARCHAR(32)  NOT NULL CONSTRAINT DF_kvkk_req_status DEFAULT (N'received'),
        created_at   DATETIME2(3)  NOT NULL CONSTRAINT DF_kvkk_req_created DEFAULT (SYSUTCDATETIME()),
        resolved_at  DATETIME2(3)  NULL
    );
    CREATE INDEX IX_kvkk_requests_user ON dbo.kvkk_requests (user_id, created_at DESC);
END
GO

-- ============================================================================
-- T-SQL TETİKLEYİCİLER (Set-Based Triggers)
-- ============================================================================

CREATE OR ALTER TRIGGER dbo.trg_follows_after_insert
ON dbo.follows
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE u
    SET followers_count = u.followers_count + agg.cnt
    FROM dbo.users u
    INNER JOIN (
        SELECT following_id, COUNT(*) AS cnt FROM inserted GROUP BY following_id
    ) agg ON u.id = agg.following_id;

    UPDATE u
    SET following_count = u.following_count + agg.cnt
    FROM dbo.users u
    INNER JOIN (
        SELECT follower_id, COUNT(*) AS cnt FROM inserted GROUP BY follower_id
    ) agg ON u.id = agg.follower_id;
END
GO

CREATE OR ALTER TRIGGER dbo.trg_follows_after_delete
ON dbo.follows
AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE u
    SET followers_count = CASE WHEN u.followers_count >= agg.cnt THEN u.followers_count - agg.cnt ELSE 0 END
    FROM dbo.users u
    INNER JOIN (
        SELECT following_id, COUNT(*) AS cnt FROM deleted GROUP BY following_id
    ) agg ON u.id = agg.following_id;

    UPDATE u
    SET following_count = CASE WHEN u.following_count >= agg.cnt THEN u.following_count - agg.cnt ELSE 0 END
    FROM dbo.users u
    INNER JOIN (
        SELECT follower_id, COUNT(*) AS cnt FROM deleted GROUP BY follower_id
    ) agg ON u.id = agg.follower_id;
END
GO

CREATE OR ALTER TRIGGER dbo.trg_likes_after_insert
ON dbo.likes
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE p
    SET likes_count = p.likes_count + agg.cnt
    FROM dbo.posts p
    INNER JOIN (
        SELECT post_id, COUNT(*) AS cnt FROM inserted GROUP BY post_id
    ) agg ON p.id = agg.post_id;
END
GO

CREATE OR ALTER TRIGGER dbo.trg_likes_after_delete
ON dbo.likes
AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE p
    SET likes_count = CASE WHEN p.likes_count >= agg.cnt THEN p.likes_count - agg.cnt ELSE 0 END
    FROM dbo.posts p
    INNER JOIN (
        SELECT post_id, COUNT(*) AS cnt FROM deleted GROUP BY post_id
    ) agg ON p.id = agg.post_id;
END
GO
