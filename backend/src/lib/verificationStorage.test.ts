import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const storageMock = vi.hoisted(() => ({
  config: {
    cloudflareR2AccountId: "a".repeat(32),
    cloudflareR2Bucket: "verification-test",
    cloudflareR2AccessKeyId: "r2-access-key",
    cloudflareR2SecretAccessKey: "r2-secret-key",
    awsRegion: "us-east-1",
    verificationS3Bucket: "legacy-verification",
  },
  clients: [] as Array<{ options: Record<string, unknown> }>,
  commands: [] as Array<{ name: string; input: Record<string, unknown> }>,
  send: vi.fn(),
  signedUrl: vi.fn(),
}));

vi.mock("./config", () => ({ config: storageMock.config }));
vi.mock("@aws-sdk/client-s3", () => {
  class MockS3Client {
    constructor(readonly options: Record<string, unknown>) {
      storageMock.clients.push({ options });
    }

    send(command: { constructor: { name: string }; input: Record<string, unknown> }) {
      return storageMock.send(this.options, command);
    }
  }
  class MockCommand {
    constructor(readonly input: Record<string, unknown>) {
      storageMock.commands.push({
        name: this.constructor.name,
        input,
      });
    }
  }
  class MockS3ServiceException extends Error {
    readonly $metadata: { httpStatusCode?: number };

    constructor(options: { name: string; statusCode?: number }) {
      super(options.name);
      this.name = options.name;
      this.$metadata = { httpStatusCode: options.statusCode };
    }
  }
  return {
    GetObjectCommand: class GetObjectCommand extends MockCommand {},
    HeadObjectCommand: class HeadObjectCommand extends MockCommand {},
    PutObjectCommand: class PutObjectCommand extends MockCommand {},
    S3Client: MockS3Client,
    S3ServiceException: MockS3ServiceException,
  };
});
vi.mock("@aws-sdk/s3-request-presigner", () => ({
  getSignedUrl: (...args: unknown[]) => storageMock.signedUrl(...args),
}));

import {
  createUploadUrl,
  createVerificationAssetDownloadUrl,
  getVerificationAssetBytes,
  verificationStorageConfigured,
  verifyVerificationAsset,
} from "./verificationStorage";

beforeEach(() => {
  storageMock.commands.length = 0;
  storageMock.send.mockReset();
  storageMock.signedUrl.mockReset().mockResolvedValue("https://r2.example.test/signed");
});

afterEach(() => vi.clearAllMocks());

describe("Cloudflare R2 verification storage", () => {
  it("creates short-lived uploads in a namespaced private R2 bucket", async () => {
    expect(verificationStorageConfigured).toBe(true);

    const result = await createUploadUrl({
      userId: "provider-1",
      type: "ID_FRONT",
      contentType: "image/jpeg",
      sizeBytes: 4096,
    });

    expect(result.key).toMatch(
      /^r2\/verification\/provider-1\/id_front\/[0-9a-f-]+$/,
    );
    expect(storageMock.clients[0].options).toMatchObject({
      region: "auto",
      endpoint: `https://${"a".repeat(32)}.r2.cloudflarestorage.com`,
      credentials: {
        accessKeyId: "r2-access-key",
        secretAccessKey: "r2-secret-key",
      },
    });
    expect(storageMock.commands[0]).toMatchObject({
      name: "PutObjectCommand",
      input: {
        Bucket: "verification-test",
        Key: result.key,
        ContentType: "image/jpeg",
        ContentLength: 4096,
      },
    });
    expect(storageMock.commands[0].input).not.toHaveProperty(
      "ServerSideEncryption",
    );
    expect(storageMock.signedUrl).toHaveBeenCalledWith(
      expect.anything(),
      expect.anything(),
      expect.objectContaining({ expiresIn: 600 }),
    );
  });

  it("uses R2 for new keys and legacy S3 only for pre-migration keys", async () => {
    storageMock.send.mockResolvedValue({
      ContentLength: 10,
      ContentType: "image/jpeg",
    });

    expect(
      await verifyVerificationAsset({
        s3Key: "r2/verification/provider-1/id_front/id",
        contentType: "image/jpeg",
        sizeBytes: 10,
      }),
    ).toBe(true);
    expect(
      await verifyVerificationAsset({
        s3Key: "verification/provider-1/id_front/legacy",
        contentType: "image/jpeg",
        sizeBytes: 10,
      }),
    ).toBe(true);

    expect(storageMock.send).toHaveBeenNthCalledWith(
      1,
      expect.objectContaining({ region: "auto" }),
      expect.objectContaining({
        input: {
          Bucket: "verification-test",
          Key: "r2/verification/provider-1/id_front/id",
        },
      }),
    );
    expect(storageMock.send).toHaveBeenNthCalledWith(
      2,
      expect.objectContaining({ region: "us-east-1" }),
      expect.objectContaining({
        input: {
          Bucket: "legacy-verification",
          Key: "verification/provider-1/id_front/legacy",
        },
      }),
    );
  });

  it("reads identity bytes and signs private preview URLs from R2", async () => {
    storageMock.send.mockResolvedValue({
      ContentLength: 4,
      ContentType: "image/jpeg",
      Body: { transformToByteArray: async () => Uint8Array.from([1, 2, 3, 4]) },
    });
    const key = "r2/verification/provider-1/id_front/id";

    await expect(
      getVerificationAssetBytes({
        s3Key: key,
        contentType: "image/jpeg",
        sizeBytes: 4,
        maxBytes: 10,
      }),
    ).resolves.toEqual(Buffer.from([1, 2, 3, 4]));
    await expect(
      createVerificationAssetDownloadUrl({
        s3Key: key,
        contentType: "image/jpeg",
      }),
    ).resolves.toBe("https://r2.example.test/signed");
    expect(storageMock.signedUrl).toHaveBeenLastCalledWith(
      expect.anything(),
      expect.anything(),
      { expiresIn: 60 },
    );
  });
});
