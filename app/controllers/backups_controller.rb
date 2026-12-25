# Database backup/restore for the admin web dashboard.
class BackupsController < ApplicationController
  before_action :require_admin!

  def index
    @backups = BackupService.list
  end

  # Create a new database backup file.
  def create
    filename = BackupService.backup!
    redirect_to backups_path, notice: "Database backup created: #{filename}."
  rescue BackupService::Error => e
    redirect_to backups_path, alert: "Backup failed: #{e.message}"
  end

  # Restore the database from an uploaded backup file.
  def restore
    file = params[:file]
    unless file
      redirect_to backups_path, alert: "Please choose a backup file." and return
    end

    BackupService.restore!(file)
    redirect_to backups_path, notice: "Database restored from #{file.original_filename}."
  rescue BackupService::Error => e
    redirect_to backups_path, alert: "Restore failed: #{e.message}"
  end

  # Download an existing backup file.
  def download
    filename = params[:filename].to_s
    path = BackupService::BACKUP_DIR.join(filename)

    # Safety: never escape the backup directory.
    unless path.to_s.start_with?(BackupService::BACKUP_DIR.to_s) && File.file?(path)
      redirect_to backups_path, alert: "Backup not found." and return
    end

    send_file path, type: "application/sql", disposition: "attachment", filename: filename
  end
end
