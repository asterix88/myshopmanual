"""The Cloudflare R2 bucket that holds the manuals, through its S3 API.

Shared by upload_r2.py (update.bat on the PC), server_build.py (the GitHub
workflow "Build manual") and migrate_to_server.py. Keys come from the
environment, never from a file in git:

    R2_ACCOUNT_ID         Cloudflare account id (CLOUDFLARE_ACCOUNT_ID works too)
    R2_ACCESS_KEY_ID      from Cloudflare dashboard, R2 > Manage API tokens
    R2_SECRET_ACCESS_KEY
    R2_BUCKET             default: mymanual

R2_ENDPOINT overrides the address (a local S3 server in tests).
"""

import os
from pathlib import Path

CONTENT_TYPES = {
    ".pdf": "application/pdf",
    ".jpg": "image/jpeg",
    ".json": "application/json",
    ".txt": "text/plain; charset=utf-8",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
}


def missing_keys() -> list[str]:
    """The environment variables still to fill in, by name."""
    wanted = {
        "R2_ACCOUNT_ID": os.environ.get("R2_ACCOUNT_ID") or os.environ.get("CLOUDFLARE_ACCOUNT_ID")
                         or os.environ.get("R2_ENDPOINT"),
        "R2_ACCESS_KEY_ID": os.environ.get("R2_ACCESS_KEY_ID"),
        "R2_SECRET_ACCESS_KEY": os.environ.get("R2_SECRET_ACCESS_KEY"),
    }
    return [name for name, value in wanted.items() if not value]


def content_type(key: str) -> str:
    return CONTENT_TYPES.get(Path(key).suffix.lower(), "application/octet-stream")


class Bucket:
    """One R2 bucket: list, read, write, copy and delete objects by key."""

    def __init__(self):
        import boto3  # imported here so --help works without it installed

        account = os.environ.get("R2_ACCOUNT_ID") or os.environ.get("CLOUDFLARE_ACCOUNT_ID")
        endpoint = os.environ.get("R2_ENDPOINT") or f"https://{account}.r2.cloudflarestorage.com"
        self.s3 = boto3.client(
            "s3",
            endpoint_url=endpoint,
            aws_access_key_id=os.environ["R2_ACCESS_KEY_ID"],
            aws_secret_access_key=os.environ["R2_SECRET_ACCESS_KEY"],
            region_name="auto",
        )
        self.name = os.environ.get("R2_BUCKET") or "mymanual"

    def keys(self, prefix: str = "") -> list[str]:
        """Every key starting with prefix, sorted."""
        found = []
        for page in self.s3.get_paginator("list_objects_v2").paginate(Bucket=self.name, Prefix=prefix):
            found.extend(obj["Key"] for obj in page.get("Contents", []))
        return sorted(found)

    def exists(self, key: str) -> bool:
        return key in self.keys(key)

    def sha256(self, key: str) -> str | None:
        """The sha256 saved with the object when it was uploaded, if any."""
        try:
            head = self.s3.head_object(Bucket=self.name, Key=key)
        except self.s3.exceptions.ClientError:
            return None
        return head.get("Metadata", {}).get("sha256")

    def download(self, key: str, target: Path) -> None:
        target.parent.mkdir(parents=True, exist_ok=True)
        self.s3.download_file(self.name, key, str(target))

    def read_text(self, key: str) -> str:
        return self.s3.get_object(Bucket=self.name, Key=key)["Body"].read().decode("utf-8")

    def upload(self, path: Path, key: str, sha256: str | None = None, no_cache: bool = False) -> None:
        extra = {"ContentType": content_type(key)}
        if sha256:
            extra["Metadata"] = {"sha256": sha256}
        if no_cache:
            extra["CacheControl"] = "no-cache"
        self.s3.upload_file(str(path), self.name, key, ExtraArgs=extra)

    def write_text(self, key: str, text: str) -> None:
        self.s3.put_object(Bucket=self.name, Key=key, Body=text.encode("utf-8"),
                           ContentType=content_type(key), CacheControl="no-cache")

    def copy(self, key: str, new_key: str, metadata: dict[str, str] | None = None) -> None:
        """Copies key to new_key, with new metadata when given."""
        extra = ({"Metadata": metadata, "MetadataDirective": "REPLACE", "ContentType": content_type(new_key)}
                 if metadata else {})
        self.s3.copy_object(Bucket=self.name, Key=new_key, CopySource={"Bucket": self.name, "Key": key}, **extra)

    def delete(self, key: str) -> None:
        self.s3.delete_object(Bucket=self.name, Key=key)
