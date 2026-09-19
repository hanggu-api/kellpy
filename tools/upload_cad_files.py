#!/usr/bin/env python3
"""
CAD File Upload Script
Uploads collected CAD files to a remote database with data integrity verification
and secure connection protocols.

Usage:
    python upload_cad_files.py --source-dir /path/to/cad/files --config config.yaml
    python upload_cad_files.py --source-dir /path/to/cad/files --db-url postgresql://user:pass@host:5432/db
"""

import os
import sys
import hashlib
import logging
import argparse
import asyncio
import json
from pathlib import Path
from dataclasses import dataclass, field
from typing import Optional, List, Dict, Any
from datetime import datetime
from contextlib import asynccontextmanager

import asyncpg
import aiofiles
from tqdm.asyncio import tqdm_asyncio
from dotenv import load_dotenv

# Load .env file
load_dotenv()


@dataclass
class CADFile:
    """Represents a CAD file with metadata."""
    path: Path
    filename: str
    size: int
    checksum: str
    file_type: str
    metadata: Dict[str, Any] = field(default_factory=dict)
    upload_id: Optional[str] = None
    uploaded_at: Optional[datetime] = None


@dataclass
class DatabaseConfig:
    """Database connection configuration."""
    host: str
    port: int
    database: str
    user: str
    password: str
    ssl_mode: str = "require"
    pool_min_size: int = 5
    pool_max_size: int = 20
    command_timeout: int = 60
    connect_timeout: int = 30

    @property
    def dsn(self) -> str:
        return (
            f"postgresql://{self.user}:{self.password}@{self.host}:{self.port}/{self.database}"
            f"?sslmode={self.ssl_mode}"
        )

    @classmethod
    def from_url(cls, url: str) -> "DatabaseConfig":
        """Parse database URL into config."""
        from urllib.parse import urlparse, parse_qs
        parsed = urlparse(url)
        query = parse_qs(parsed.query)
        return cls(
            host=parsed.hostname or "localhost",
            port=parsed.port or 5432,
            database=parsed.path.lstrip("/") if parsed.path else "postgres",
            user=parsed.username or "postgres",
            password=parsed.password or "",
            ssl_mode=query.get("sslmode", ["require"])[0],
        )


@dataclass
class UploadConfig:
    """Upload process configuration."""
    source_dir: Path
    file_extensions: List[str] = field(default_factory=lambda: [".dwg", ".dxf", ".dgn", ".stp", ".step", ".iges", ".igs", ".sat", ".sab", ".prt", ".asm", ".sldprt", ".sldasm"])
    batch_size: int = 50
    max_retries: int = 3
    retry_delay: float = 2.0
    verify_checksum: bool = True
    compute_metadata: bool = True
    parallel_uploads: int = 4
    chunk_size: int = 1024 * 1024  # 1MB chunks for large files


class ChecksumCalculator:
    """Calculate and verify file checksums."""

    @staticmethod
    def calculate(file_path: Path, algorithm: str = "sha256") -> str:
        """Calculate file checksum."""
        hash_func = hashlib.new(algorithm)
        with open(file_path, "rb") as f:
            for chunk in iter(lambda: f.read(8192), b""):
                hash_func.update(chunk)
        return hash_func.hexdigest()

    @staticmethod
    async def calculate_async(file_path: Path, algorithm: str = "sha256") -> str:
        """Calculate file checksum asynchronously."""
        hash_func = hashlib.new(algorithm)
        async with aiofiles.open(file_path, "rb") as f:
            while chunk := await f.read(8192):
                hash_func.update(chunk)
        return hash_func.hexdigest()

    @staticmethod
    def verify(file_path: Path, expected_checksum: str, algorithm: str = "sha256") -> bool:
        """Verify file checksum matches expected value."""
        actual = ChecksumCalculator.calculate(file_path, algorithm)
        return actual == expected_checksum


class CADMetadataExtractor:
    """Extract metadata from CAD files."""

    @staticmethod
    def extract(file_path: Path) -> Dict[str, Any]:
        """Extract basic metadata from CAD file."""
        stat = file_path.stat()
        metadata = {
            "file_size": stat.st_size,
            "created_at": datetime.fromtimestamp(stat.st_ctime).isoformat(),
            "modified_at": datetime.fromtimestamp(stat.st_mtime).isoformat(),
            "extension": file_path.suffix.lower(),
        }

        # Try to extract format-specific metadata
        if file_path.suffix.lower() in [".dwg", ".dxf"]:
            metadata.update(CADMetadataExtractor._extract_dwg_dxf(file_path))
        elif file_path.suffix.lower() in [".stp", ".step"]:
            metadata.update(CADMetadataExtractor._extract_step(file_path))

        return metadata

    @staticmethod
    def _extract_dwg_dxf(file_path: Path) -> Dict[str, Any]:
        """Extract metadata from DWG/DXF files."""
        metadata = {}
        try:
            with open(file_path, "rb") as f:
                header = f.read(1024)
                if b"AC10" in header:
                    # DXF version detection
                    import re
                    match = re.search(rb"AC10(\d{2})", header)
                    if match:
                        version_map = {
                            b"12": "R12", b"14": "R13", b"15": "R14",
                            b"18": "R2000", b"21": "R2004", b"24": "R2007",
                            b"27": "R2010", b"30": "R2013", b"32": "R2018"
                        }
                        metadata["dxf_version"] = version_map.get(match.group(1), "Unknown")
        except Exception:
            pass
        return metadata

    @staticmethod
    def _extract_step(file_path: Path) -> Dict[str, Any]:
        """Extract metadata from STEP files."""
        metadata = {}
        try:
            with open(file_path, "r", encoding="utf-8", errors="ignore") as f:
                for i, line in enumerate(f):
                    if i > 50:
                        break
                    if line.startswith("FILE_DESCRIPTION"):
                        metadata["description"] = line.strip()
                    elif line.startswith("FILE_NAME"):
                        metadata["file_name"] = line.strip()
                    elif line.startswith("FILE_SCHEMA"):
                        metadata["schema"] = line.strip()
        except Exception:
            pass
        return metadata


class DatabaseManager:
    """Manage database connections and operations."""

    def __init__(self, config: DatabaseConfig):
        self.config = config
        self._pool: Optional[asyncpg.Pool] = None

    async def connect(self) -> None:
        """Establish database connection pool."""
        self._pool = await asyncpg.create_pool(
            dsn=self.config.dsn,
            min_size=self.config.pool_min_size,
            max_size=self.config.pool_max_size,
            command_timeout=self.config.command_timeout,
            timeout=self.config.connect_timeout,
        )
        await self._ensure_schema()

    async def _ensure_schema(self) -> None:
        """Ensure required database schema exists."""
        async with self._pool.acquire() as conn:
            await conn.execute("""
                CREATE TABLE IF NOT EXISTS cad_files (
                    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                    filename VARCHAR(500) NOT NULL,
                    file_path VARCHAR(1000) NOT NULL,
                    file_size BIGINT NOT NULL,
                    checksum VARCHAR(128) NOT NULL UNIQUE,
                    file_type VARCHAR(50) NOT NULL,
                    metadata JSONB DEFAULT '{}',
                    upload_status VARCHAR(20) DEFAULT 'pending',
                    upload_id VARCHAR(100),
                    uploaded_at TIMESTAMPTZ,
                    created_at TIMESTAMPTZ DEFAULT NOW(),
                    updated_at TIMESTAMPTZ DEFAULT NOW()
                );

                CREATE INDEX IF NOT EXISTS idx_cad_files_filename ON cad_files(filename);
                CREATE INDEX IF NOT EXISTS idx_cad_files_upload_status ON cad_files(upload_status);
                CREATE INDEX IF NOT EXISTS idx_cad_files_uploaded_at ON cad_files(uploaded_at);

                CREATE TABLE IF NOT EXISTS upload_sessions (
                    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                    session_id VARCHAR(100) UNIQUE NOT NULL,
                    source_directory VARCHAR(1000) NOT NULL,
                    total_files INTEGER DEFAULT 0,
                    successful_uploads INTEGER DEFAULT 0,
                    failed_uploads INTEGER DEFAULT 0,
                    started_at TIMESTAMPTZ DEFAULT NOW(),
                    completed_at TIMESTAMPTZ,
                    status VARCHAR(20) DEFAULT 'running'
                );

                CREATE INDEX IF NOT EXISTS idx_upload_sessions_session_id ON upload_sessions(session_id);
            """)

    async def create_upload_session(self, session_id: str, source_dir: str) -> str:
        """Create a new upload session record."""
        async with self._pool.acquire() as conn:
            row = await conn.fetchrow("""
                INSERT INTO upload_sessions (session_id, source_directory)
                VALUES ($1, $2)
                RETURNING id
            """, session_id, source_dir)
            return str(row["id"])

    async def update_session(self, session_id: str, **kwargs) -> None:
        """Update upload session statistics."""
        set_clause = ", ".join(f"{k} = ${i+2}" for i, k in enumerate(kwargs.keys()))
        values = list(kwargs.values())

        async with self._pool.acquire() as conn:
            await conn.execute(
                f"UPDATE upload_sessions SET {set_clause} WHERE session_id = $1",
                session_id, *values
            )

    async def insert_file_record(self, cad_file: CADFile, session_id: str) -> str:
        """Insert CAD file record into database."""
        async with self._pool.acquire() as conn:
            row = await conn.fetchrow("""
                INSERT INTO cad_files (
                    filename, file_path, file_size, checksum, file_type, metadata, upload_id
                ) VALUES ($1, $2, $3, $4, $5, $6, $7)
                ON CONFLICT (checksum) DO UPDATE SET
                    filename = EXCLUDED.filename,
                    file_path = EXCLUDED.file_path,
                    file_size = EXCLUDED.file_size,
                    file_type = EXCLUDED.file_type,
                    metadata = EXCLUDED.metadata,
                    upload_id = EXCLUDED.upload_id,
                    updated_at = NOW()
                RETURNING id
            """, cad_file.filename, str(cad_file.path), cad_file.size,
                cad_file.checksum, cad_file.file_type, json.dumps(cad_file.metadata), session_id)
            return str(row["id"])

    async def update_file_status(
        self, file_id: str, status: str, uploaded_at: Optional[datetime] = None
    ) -> None:
        """Update file upload status."""
        async with self._pool.acquire() as conn:
            if uploaded_at:
                await conn.execute("""
                    UPDATE cad_files SET upload_status = $1, uploaded_at = $2, updated_at = NOW()
                    WHERE id = $3
                """, status, uploaded_at, file_id)
            else:
                await conn.execute("""
                    UPDATE cad_files SET upload_status = $1, updated_at = NOW()
                    WHERE id = $3
                """, status, file_id)

    async def check_duplicate(self, checksum: str) -> Optional[Dict]:
        """Check if file with same checksum already exists."""
        async with self._pool.acquire() as conn:
            return await conn.fetchrow(
                "SELECT id, filename, uploaded_at FROM cad_files WHERE checksum = $1",
                checksum
            )

    async def close(self) -> None:
        """Close database connection pool."""
        if self._pool:
            await self._pool.close()


class CADFileUploader:
    """Main uploader class for CAD files."""

    def __init__(self, db_manager: Optional[DatabaseManager], config: UploadConfig):
        self.db = db_manager
        self.config = config
        self.session_id = f"upload_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        self.stats = {"total": 0, "success": 0, "failed": 0, "skipped": 0, "errors": []}
        self.dry_run = db_manager is None

    async def scan_files(self) -> List[CADFile]:
        """Scan source directory for CAD files."""
        files = []
        for ext in self.config.file_extensions:
            files.extend(self.config.source_dir.rglob(f"*{ext}"))
            files.extend(self.config.source_dir.rglob(f"*{ext.upper()}"))

        cad_files = []
        for file_path in files:
            if file_path.is_file():
                cad_file = await self._create_cad_file(file_path)
                cad_files.append(cad_file)

        self.stats["total"] = len(cad_files)
        logging.info(f"Found {len(cad_files)} CAD files to process")
        return cad_files

    async def _create_cad_file(self, file_path: Path) -> CADFile:
        """Create CADFile object with metadata."""
        checksum = await ChecksumCalculator.calculate_async(file_path)
        metadata = {}

        if self.config.compute_metadata:
            metadata = CADMetadataExtractor.extract(file_path)

        return CADFile(
            path=file_path,
            filename=file_path.name,
            size=file_path.stat().st_size,
            checksum=checksum,
            file_type=file_path.suffix.lower().lstrip("."),
            metadata=metadata,
        )

    async def upload_file(self, cad_file: CADFile) -> bool:
        """Upload a single CAD file with integrity verification."""
        if self.dry_run:
            logging.info(f"[DRY-RUN] Would upload: {cad_file.filename} ({cad_file.size} bytes, {cad_file.checksum[:16]}...)")
            self.stats["success"] += 1
            return True

        try:
            # Check for duplicates
            if self.config.verify_checksum:
                existing = await self.db.check_duplicate(cad_file.checksum)
                if existing:
                    logging.info(f"Skipping duplicate: {cad_file.filename} (checksum match)")
                    self.stats["skipped"] += 1
                    return True

            # Verify local file integrity
            if self.config.verify_checksum:
                verified = await asyncio.to_thread(
                    ChecksumCalculator.verify, cad_file.path, cad_file.checksum
                )
                if not verified:
                    raise ValueError(f"Checksum verification failed for {cad_file.filename}")

            # Insert database record
            file_id = await self.db.insert_file_record(cad_file, self.session_id)
            cad_file.upload_id = file_id

            # Mark as uploaded
            uploaded_at = datetime.now()
            await self.db.update_file_status(file_id, "completed", uploaded_at)
            cad_file.uploaded_at = uploaded_at

            self.stats["success"] += 1
            logging.info(f"Uploaded: {cad_file.filename} ({cad_file.size} bytes)")
            return True

        except Exception as e:
            self.stats["failed"] += 1
            error_msg = f"Failed to upload {cad_file.filename}: {str(e)}"
            self.stats["errors"].append(error_msg)
            logging.error(error_msg)

            if cad_file.upload_id:
                await self.db.update_file_status(cad_file.upload_id, "failed")

            return False

    async def upload_batch(self, cad_files: List[CADFile]) -> None:
        """Upload a batch of CAD files with parallelism control."""
        semaphore = asyncio.Semaphore(self.config.parallel_uploads)

        async def upload_with_semaphore(cad_file: CADFile):
            async with semaphore:
                return await self.upload_file(cad_file)

        tasks = [upload_with_semaphore(f) for f in cad_files]
        await tqdm_asyncio.gather(*tasks, desc="Uploading CAD files")

    async def run(self) -> Dict[str, Any]:
        """Run the complete upload process."""
        logging.info(f"Starting upload session: {self.session_id}")

        if not self.dry_run:
            # Create session record
            await self.db.create_upload_session(
                self.session_id, str(self.config.source_dir)
            )

        # Scan files
        cad_files = await self.scan_files()

        if not self.dry_run:
            await self.db.update_session(self.session_id, total_files=len(cad_files))

        # Process in batches
        for i in range(0, len(cad_files), self.config.batch_size):
            batch = cad_files[i:i + self.config.batch_size]
            logging.info(f"Processing batch {i//self.config.batch_size + 1}/{(len(cad_files)-1)//self.config.batch_size + 1}")
            await self.upload_batch(batch)

            # Update session progress
            if not self.dry_run:
                await self.db.update_session(
                    self.session_id,
                    successful_uploads=self.stats["success"],
                    failed_uploads=self.stats["failed"]
                )

        # Finalize session
        if not self.dry_run:
            await self.db.update_session(
                self.session_id,
                status="completed",
                completed_at=datetime.now(),
                successful_uploads=self.stats["success"],
                failed_uploads=self.stats["failed"]
            )

        logging.info(f"Upload complete: {self.stats}")
        return self.stats


def setup_logging(level: str = "INFO") -> None:
    """Configure logging."""
    logging.basicConfig(
        level=getattr(logging, level.upper()),
        format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
        handlers=[
            logging.StreamHandler(sys.stdout),
            logging.FileHandler(f"cad_upload_{datetime.now().strftime('%Y%m%d_%H%M%S')}.log")
        ]
    )


def load_config(config_path: Path) -> Dict[str, Any]:
    """Load configuration from YAML file."""
    with open(config_path) as f:
        return yaml.safe_load(f)


async def main():
    parser = argparse.ArgumentParser(description="Upload CAD files to remote database")
    parser.add_argument("--source-dir", type=Path, required=True, help="Source directory containing CAD files")
    parser.add_argument("--config", type=Path, help="YAML configuration file")
    parser.add_argument("--db-url", help="Database connection URL (postgresql://...)")
    parser.add_argument("--host", help="Database host")
    parser.add_argument("--port", type=int, default=5432, help="Database port")
    parser.add_argument("--database", help="Database name")
    parser.add_argument("--user", help="Database user")
    parser.add_argument("--password", help="Database password")
    parser.add_argument("--ssl-mode", default="require", choices=["disable", "allow", "prefer", "require", "verify-ca", "verify-full"])
    parser.add_argument("--batch-size", type=int, default=50, help="Batch size for uploads")
    parser.add_argument("--parallel", type=int, default=4, help="Number of parallel uploads")
    parser.add_argument("--no-verify", action="store_true", help="Skip checksum verification")
    parser.add_argument("--dry-run", action="store_true", help="Scan files only, no database upload")
    parser.add_argument("--log-level", default="INFO", choices=["DEBUG", "INFO", "WARNING", "ERROR"])
    args = parser.parse_args()

    setup_logging(args.log_level)

    # Load configuration
    if args.config:
        config_data = load_config(args.config)
        db_config = DatabaseConfig(**config_data.get("database", {}))
        upload_config_data = config_data.get("upload", {}).copy()
        upload_config_data.pop("source_dir", None)  # CLI overrides config
        upload_config = UploadConfig(
            source_dir=args.source_dir,
            **upload_config_data
        )
    else:
        # Build from CLI args
        if args.db_url:
            db_config = DatabaseConfig.from_url(args.db_url)
        else:
            db_config = DatabaseConfig(
                host=args.host or "localhost",
                port=args.port,
                database=args.database or "postgres",
                user=args.user or "postgres",
                password=args.password or "",
                ssl_mode=args.ssl_mode,
            )

        upload_config = UploadConfig(
            source_dir=args.source_dir,
            batch_size=args.batch_size,
            parallel_uploads=args.parallel,
            verify_checksum=not args.no_verify,
        )

# Validate source directory
    if not upload_config.source_dir.exists():
        logging.error(f"Source directory does not exist: {upload_config.source_dir}")
        sys.exit(1)

    # Initialize components
    db_manager = None
    if not args.dry_run:
        db_manager = DatabaseManager(db_config)
        uploader = CADFileUploader(db_manager, upload_config)
    else:
        uploader = CADFileUploader(None, upload_config)

    try:
        if not args.dry_run:
            await db_manager.connect()
        stats = await uploader.run()

        # Print summary
        print("\n" + "="*50)
        print("UPLOAD SUMMARY")
        print("="*50)
        print(f"Total files:      {stats['total']}")
        print(f"Successful:       {stats['success']}")
        print(f"Failed:           {stats['failed']}")
        print(f"Skipped (dup):    {stats['skipped']}")
        if stats['errors']:
            print(f"\nErrors ({len(stats['errors'])}):")
            for error in stats['errors'][:10]:
                print(f"  - {error}")
            if len(stats['errors']) > 10:
                print(f"  ... and {len(stats['errors']) - 10} more")

        sys.exit(0 if stats['failed'] == 0 else 1)

    except Exception as e:
        logging.exception("Upload process failed")
        sys.exit(1)
    finally:
        if db_manager:
            await db_manager.close()


if __name__ == "__main__":
    asyncio.run(main())