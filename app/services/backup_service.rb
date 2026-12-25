# Creates and restores Postgres backups using the `pg_dump` / `psql` CLI tools.
#
# Backup files are stored under `Rails.root.join("backups")` (gitignored).
# All operations are admin-only and intended for the web dashboard.
class BackupService
  BACKUP_DIR = Rails.root.join("backups").freeze

  class Error < StandardError; end

  # List existing backup files (newest first).
  def self.list
    return [] unless BACKUP_DIR.exist?

    Dir[BACKUP_DIR.join("*.sql")]
      .map { |path| { path: path, filename: File.basename(path), size: File.size(path), created_at: File.mtime(path) } }
      .sort_by { |b| b[:created_at] }
      .reverse
  end

  # Dump the current database to a timestamped .sql file.
  # Returns the backup filename.
  def self.backup!
    FileUtils.mkdir_p(BACKUP_DIR)

    filename = "financeapp_backup_#{Time.current.strftime("%Y%m%d_%H%M%S")}.sql"
    path = BACKUP_DIR.join(filename)

    env = {}
    env["PGPASSWORD"] = db_config[:password] if db_config[:password]

    cmd = pg_dump_cmd + ["-f", path.to_s]

    success = system(env, *cmd, unsetenv_others: false)

    unless success && File.exist?(path) && File.size(path).positive?
      raise Error, "pg_dump failed to create backup #{filename}"
    end

    filename
  end

  # Restore the database from an uploaded .sql backup file.
  # `file` is an ActionDispatch::Http::UploadedFile or a path-like object.
  def self.restore!(file)
    path = file.respond_to?(:path) ? file.path : file.to_s

    unless File.exist?(path) && File.size(path).positive?
      raise Error, "Backup file is missing or empty"
    end

    env = {}
    env["PGPASSWORD"] = db_config[:password] if db_config[:password]

    success = system(env, *psql_cmd, "-f", path, unsetenv_others: false)

    unless success
      raise Error, "psql restore failed"
    end
  end

  def self.db_config
    ActiveRecord::Base.connection_config
  end

  def self.pg_dump_cmd
    config = db_config
    cmd = ["pg_dump"]
    cmd << "-h" << config[:host] if config[:host]
    cmd << "-p" << config[:port].to_s if config[:port]
    cmd << "-U" << config[:username] if config[:username]
    cmd << "-d" << config[:database] if config[:database]
    cmd
  end

  def self.psql_cmd
    config = db_config
    cmd = ["psql"]
    cmd << "-h" << config[:host] if config[:host]
    cmd << "-p" << config[:port].to_s if config[:port]
    cmd << "-U" << config[:username] if config[:username]
    cmd << "-d" << config[:database] if config[:database]
    cmd
  end
end
