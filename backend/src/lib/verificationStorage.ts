import {
  GetObjectCommand,
  HeadObjectCommand,
  PutObjectCommand,
  S3Client,
  S3ServiceException,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { randomUUID } from "node:crypto";
import { config } from "./config";

const r2Bucket = config.cloudflareR2Bucket;
const r2Client =
  config.cloudflareR2AccountId &&
  r2Bucket &&
  config.cloudflareR2AccessKeyId &&
  config.cloudflareR2SecretAccessKey
    ? new S3Client({
        region: "auto",
        endpoint: `https://${config.cloudflareR2AccountId}.r2.cloudflarestorage.com`,
        credentials: {
          accessKeyId: config.cloudflareR2AccessKeyId,
          secretAccessKey: config.cloudflareR2SecretAccessKey,
        },
      })
    : null;
const legacyS3Bucket = config.verificationS3Bucket;
const legacyS3Client =
  config.awsRegion && legacyS3Bucket
    ? new S3Client({ region: config.awsRegion })
    : null;

export const verificationStorageConfigured = Boolean(r2Client && r2Bucket);

function objectStoreForKey(key: string): { client: S3Client; bucket: string } {
  if (key.startsWith("r2/")) {
    if (!r2Client || !r2Bucket) {
      throw new Error("Cloudflare R2 de verificacao nao configurado");
    }
    return { client: r2Client, bucket: r2Bucket };
  }
  if (!legacyS3Client || !legacyS3Bucket) {
    throw new Error("Armazenamento legado de verificacao nao configurado");
  }
  return { client: legacyS3Client, bucket: legacyS3Bucket };
}

function isNotFound(error: unknown): boolean {
  return (
    error instanceof S3ServiceException &&
    (error.$metadata.httpStatusCode === 404 ||
      error.name === "NotFound" ||
      error.name === "NoSuchKey")
  );
}

export async function createUploadUrl(input: {
  userId: string;
  type: string;
  contentType: string;
  sizeBytes: number;
}) {
  if (!r2Client || !r2Bucket) {
    throw new Error("Cloudflare R2 de verificacao nao configurado");
  }
  const key = `r2/verification/${input.userId}/${input.type.toLowerCase()}/${randomUUID()}`;
  const command = new PutObjectCommand({
    Bucket: r2Bucket,
    Key: key,
    ContentType: input.contentType,
    ContentLength: input.sizeBytes,
  });
  return {
    key,
    uploadUrl: await getSignedUrl(r2Client, command, {
      expiresIn: 600,
      signableHeaders: new Set(["content-type"]),
    }),
  };
}

export async function verifyVerificationAsset(input: {
  s3Key: string;
  contentType: string;
  sizeBytes: number;
}): Promise<boolean> {
  const { client, bucket } = objectStoreForKey(input.s3Key);
  try {
    const object = await client.send(
      new HeadObjectCommand({ Bucket: bucket, Key: input.s3Key }),
    );
    return (
      object.ContentLength === input.sizeBytes &&
      object.ContentType === input.contentType
    );
  } catch (error) {
    if (isNotFound(error)) return false;
    throw error;
  }
}

export async function getVerificationAssetBytes(input: {
  s3Key: string;
  contentType: string;
  sizeBytes: number;
  maxBytes: number;
}): Promise<Buffer | null> {
  if (input.sizeBytes > input.maxBytes) return null;
  const { client, bucket } = objectStoreForKey(input.s3Key);

  try {
    const object = await client.send(
      new GetObjectCommand({ Bucket: bucket, Key: input.s3Key }),
    );
    if (
      object.ContentLength !== input.sizeBytes ||
      object.ContentType !== input.contentType ||
      !object.Body
    ) {
      return null;
    }
    const bytes = await object.Body.transformToByteArray();
    if (bytes.byteLength !== input.sizeBytes || bytes.byteLength > input.maxBytes) {
      return null;
    }
    return Buffer.from(bytes);
  } catch (error) {
    if (isNotFound(error)) return null;
    throw error;
  }
}

export async function createVerificationAssetDownloadUrl(input: {
  s3Key: string;
  contentType: string;
}): Promise<string> {
  const { client, bucket } = objectStoreForKey(input.s3Key);
  return getSignedUrl(
    client,
    new GetObjectCommand({
      Bucket: bucket,
      Key: input.s3Key,
      ResponseContentType: input.contentType,
      ResponseContentDisposition: "inline",
    }),
    { expiresIn: 60 },
  );
}
