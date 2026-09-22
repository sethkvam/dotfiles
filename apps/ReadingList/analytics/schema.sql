CREATE TABLE IF NOT EXISTS links (
    url TEXT PRIMARY KEY,
    domain TEXT NOT NULL,
    twitter_post_id TEXT,
    link_created_at TEXT NOT NULL,
    last_saved_at TEXT NOT NULL,
    occurrence_count INTEGER NOT NULL,
    latest_occurrence_id TEXT NOT NULL,
    reading_state TEXT NOT NULL CHECK (reading_state IN ('unread', 'read', 'dismissed')),
    title TEXT,
    summary_title TEXT,
    categories_json TEXT NOT NULL,
    content_status TEXT,
    content_kind TEXT,
    content_title TEXT,
    author_name TEXT,
    published_at TEXT,
    body_html TEXT,
    body_text TEXT,
    content_fetched_at TEXT,
    author_handle TEXT,
    self_text_count INTEGER NOT NULL DEFAULT 0,
    cached_image_count INTEGER,
    has_photo INTEGER CHECK (has_photo IN (0, 1)),
    has_video INTEGER CHECK (has_video IN (0, 1)),
    is_quote_tweet INTEGER CHECK (is_quote_tweet IN (0, 1)),
    is_reply_tweet INTEGER CHECK (is_reply_tweet IN (0, 1)),
    quote_tweet_parent_id TEXT,
    reply_tweet_parent_id TEXT,
    classification TEXT,
    classification_notes TEXT,
    classified_at TEXT
);
CREATE INDEX IF NOT EXISTS links_domain ON links(domain);
CREATE INDEX IF NOT EXISTS links_twitter_post_id ON links(twitter_post_id);
CREATE TABLE IF NOT EXISTS refresh_info (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    refreshed_at TEXT NOT NULL,
    source_path TEXT NOT NULL,
    source_version INTEGER NOT NULL,
    content_cache_present INTEGER NOT NULL,
    link_count INTEGER NOT NULL
);
