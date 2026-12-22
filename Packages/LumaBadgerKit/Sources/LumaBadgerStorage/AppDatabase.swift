import Foundation
import GRDB

/// Owns the application's SQLite database and schema migrations.
public final class AppDatabase: Sendable {
    public let writer: DatabaseQueue

    public init(_ writer: DatabaseQueue) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// A database stored in Application Support, which iOS does not purge.
    public static func makeDefault() throws -> AppDatabase {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let folder = support.appendingPathComponent("LumaBadger", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: folder.appendingPathComponent("lumabadger.sqlite").path)
        return try AppDatabase(queue)
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_create_bookmarks") { db in
            try db.create(table: "server_bookmarks") { table in
                table.column("id", .text).primaryKey()
                table.column("name", .text).notNull()
                table.column("base_url", .text).notNull()
                table.column("created_at", .double).notNull()
                table.column("last_used_at", .double)
            }
        }

        migrator.registerMigration("v2_create_watch_progress") { db in
            try db.create(table: "watch_progress") { table in
                table.column("server_id", .text).notNull()
                table.column("media_id", .text).notNull()
                table.column("position_seconds", .double).notNull()
                table.column("duration_seconds", .double)
                table.column("updated_at", .double).notNull()
                table.primaryKey(["server_id", "media_id"])
            }
        }

        migrator.registerMigration("v3_create_offline_media") { db in
            try db.create(table: "offline_media") { table in
                table.column("id", .text).primaryKey()
                table.column("name", .text).notNull()
                table.column("kind", .text).notNull()
                table.column("state", .text).notNull()
                table.column("local_path", .text)
                table.column("total_bytes", .integer).notNull().defaults(to: 0)
                table.column("downloaded_bytes", .integer).notNull().defaults(to: 0)
                table.column("duration_seconds", .double)
                table.column("updated_at", .double).notNull()
                table.column("error_message", .text)
            }
        }

        migrator.registerMigration("v4_add_bookmark_server_id") { db in
            try db.alter(table: "server_bookmarks") { table in
                table.add(column: "server_id", .text)
            }
        }

        migrator.registerMigration("v5_add_offline_resume_data") { db in
            try db.alter(table: "offline_media") { table in
                table.add(column: "resume_data", .blob)
            }
        }

        migrator.registerMigration("v6_add_bookmark_device_id") { db in
            try db.alter(table: "server_bookmarks") { table in
                table.add(column: "device_id", .text)
            }
        }

        migrator.registerMigration("v7_add_download_job_fields") { db in
            try db.alter(table: "offline_media") { table in
                table.add(column: "job_id", .text)
                table.add(column: "server_status", .text)
                table.add(column: "job_progress", .double)
                table.add(column: "expires_at", .double)
                table.add(column: "error_code", .text)
                table.add(column: "acknowledged", .boolean).notNull().defaults(to: false)
                table.add(column: "artifact_extension", .text)
            }
        }

        migrator.registerMigration("v8_add_offline_requested_quality") { db in
            try db.alter(table: "offline_media") { table in
                table.add(column: "requested_quality", .text)
            }
        }

        migrator.registerMigration("v9_add_bookmark_endpoints") { db in
            try db.alter(table: "server_bookmarks") { table in
                table.add(column: "endpoints_json", .text)
            }
        }

        migrator.registerMigration("v10_add_bonjour_identity") { db in
            try db.alter(table: "server_bookmarks") { table in
                table.add(column: "bonjour_service_name", .text)
                table.add(column: "bonjour_domain", .text)
            }
        }

        migrator.registerMigration("v11_normalize_requested_quality") { db in
            try db.execute(sql: """
                UPDATE offline_media SET requested_quality = 'p1080' WHERE requested_quality = 'high';
                UPDATE offline_media SET requested_quality = 'p720' WHERE requested_quality = 'medium';
                UPDATE offline_media SET requested_quality = 'p480' WHERE requested_quality = 'low';
                """)
        }

        migrator.registerMigration("v12_drop_watch_progress") { db in
            try db.drop(table: "watch_progress")
        }

        // Pre-v13 transfers have no provable owner. Keep finished local files
        // and leave interrupted records visible with manual restart guidance.
        migrator.registerMigration("v13_detach_unowned_downloads") { db in
            try db.execute(sql: """
                UPDATE offline_media SET job_id = NULL, resume_data = NULL,
                    server_status = NULL, job_progress = NULL, expires_at = NULL;
                UPDATE offline_media SET state = 'failed', error_code = 'UNASSIGNED',
                    error_message = 'Start a new download from the original server in Browse.'
                    WHERE state != 'completed';
                """)
        }

        return migrator
    }
}
