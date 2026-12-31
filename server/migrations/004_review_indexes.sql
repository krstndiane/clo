create index on posts (created_at) where deleted_at is null and (approved_at is null or hidden_at is not null);
create index on reports (post_id) where settled_at is null;
