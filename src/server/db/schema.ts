export interface AppMetadataTable {
  key: string;
  value: string;
  updated_at: string;
}

export interface UserTable {
  id: string;
  username: string;
  normalized_username: string;
  sync_code_hash: string;
  created_at: string;
  updated_at: string;
}

export interface DeviceTable {
  id: string;
  user_id: string;
  device_id: string;
  name: string | null;
  created_at: string;
  last_seen_at: string;
}

export interface SessionTable {
  id: string;
  user_id: string;
  token_hash: string;
  device_id: string;
  device_name: string | null;
  created_at: string;
  last_used_at: string;
  expires_at: string;
  revoked_at: string | null;
}

export interface LoginAttemptTable {
  id: string;
  normalized_username: string;
  ip_address: string;
  succeeded: number;
  created_at: string;
}

export interface SyncStateTable {
  user_id: string;
  revision: number;
}

export interface SyncHabitTable {
  user_id: string;
  id: string;
  updated_at: string;
  updated_by: string;
  deleted: number;
  data: string | null;
  revision: number;
}

export interface SyncEntryTable {
  user_id: string;
  id: string;
  updated_at: string;
  updated_by: string;
  deleted: number;
  data: string | null;
  revision: number;
}

export interface ServerDatabase {
  app_metadata: AppMetadataTable;
  users: UserTable;
  devices: DeviceTable;
  sessions: SessionTable;
  login_attempts: LoginAttemptTable;
  sync_state: SyncStateTable;
  sync_habits: SyncHabitTable;
  sync_entries: SyncEntryTable;
}
