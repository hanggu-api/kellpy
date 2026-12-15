import { beforeEach, describe, expect, it, vi } from 'vitest';

const awsMocks = vi.hoisted(() => ({
  rekognitionClient: vi.fn(),
  rekognitionSend: vi.fn(),
  cognitoClient: vi.fn(),
  cognitoSend: vi.fn(),
}));

vi.mock('@aws-sdk/client-rekognition', () => ({
  RekognitionClient: class {
    constructor(config: unknown) {
      awsMocks.rekognitionClient(config);
    }

    send(command: unknown) {
      return awsMocks.rekognitionSend(command);
    }
  },
  CreateFaceLivenessSessionCommand: class {
    constructor(readonly input: unknown) {}
  },
  GetFaceLivenessSessionResultsCommand: class {
    constructor(readonly input: unknown) {}
  },
}));

vi.mock('@aws-sdk/client-cognito-identity', () => ({
  CognitoIdentityClient: class {
    constructor(config: unknown) {
      awsMocks.cognitoClient(config);
    }

    send(command: unknown) {
      return awsMocks.cognitoSend(command);
    }
  },
  GetOpenIdTokenForDeveloperIdentityCommand: class {
    constructor(readonly input: unknown) {}
  },
  GetCredentialsForIdentityCommand: class {
    constructor(readonly input: unknown) {}
  },
}));

import {
  createLivenessSession,
  getLivenessResult,
  getTemporaryLivenessCredentials,
  livenessConfigured,
  livenessCredentialsConfigured,
  type AwsLivenessEnv,
} from './awsLivenessWorker';

const awsEnv: AwsLivenessEnv = {
  AWS_REGION: 'sa-east-1',
  AWS_ACCESS_KEY_ID: 'test-access-key',
  AWS_SECRET_ACCESS_KEY: 'test-secret-key',
  AWS_SESSION_TOKEN: 'test-session-token',
  COGNITO_IDENTITY_POOL_ID: 'sa-east-1:test-pool',
  COGNITO_DEVELOPER_PROVIDER_NAME: 'test-provider',
};

describe('Cloudflare Worker AWS liveness adapter', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('requires explicit regional credentials and a Cognito identity pool', () => {
    expect(livenessConfigured(awsEnv)).toBe(true);
    expect(livenessConfigured({ AWS_REGION: awsEnv.AWS_REGION })).toBe(false);
    expect(livenessCredentialsConfigured(awsEnv)).toBe(true);
    expect(livenessCredentialsConfigured({ ...awsEnv, COGNITO_IDENTITY_POOL_ID: '' })).toBe(false);
  });

  it('creates a Rekognition liveness session with audit images disabled', async () => {
    awsMocks.rekognitionSend.mockResolvedValue({ SessionId: 'session-1' });

    await expect(createLivenessSession(awsEnv, 'request-token')).resolves.toBe('session-1');

    expect(awsMocks.rekognitionClient).toHaveBeenCalledWith({
      region: 'sa-east-1',
      credentials: {
        accessKeyId: 'test-access-key',
        secretAccessKey: 'test-secret-key',
        sessionToken: 'test-session-token',
      },
    });
    expect(awsMocks.rekognitionSend).toHaveBeenCalledWith(
      expect.objectContaining({
        input: {
          ClientRequestToken: 'request-token',
          Settings: { AuditImagesLimit: 0 },
        },
      }),
    );
  });

  it('retrieves results for the requested Rekognition session', async () => {
    awsMocks.rekognitionSend.mockResolvedValue({ Status: 'SUCCEEDED', Confidence: 91 });

    await expect(getLivenessResult(awsEnv, 'session-1')).resolves.toEqual({
      Status: 'SUCCEEDED',
      Confidence: 91,
    });
    expect(awsMocks.rekognitionSend).toHaveBeenCalledWith(
      expect.objectContaining({ input: { SessionId: 'session-1' } }),
    );
  });

  it('exchanges the authenticated user for short-lived Cognito credentials', async () => {
    const expiration = new Date('2026-11-30T00:00:00.000Z');
    awsMocks.cognitoSend
      .mockResolvedValueOnce({ IdentityId: 'identity-1', Token: 'identity-token' })
      .mockResolvedValueOnce({
        Credentials: {
          AccessKeyId: 'temporary-access-key',
          SecretKey: 'temporary-secret-key',
          SessionToken: 'temporary-session-token',
          Expiration: expiration,
        },
      });

    await expect(getTemporaryLivenessCredentials(awsEnv, 'user-1')).resolves.toEqual({
      accessKeyId: 'temporary-access-key',
      secretAccessKey: 'temporary-secret-key',
      sessionToken: 'temporary-session-token',
      expiration: expiration.toISOString(),
      region: 'sa-east-1',
    });
    expect(awsMocks.cognitoSend).toHaveBeenNthCalledWith(
      1,
      expect.objectContaining({
        input: {
          IdentityPoolId: 'sa-east-1:test-pool',
          Logins: { 'test-provider': 'user-1' },
          TokenDuration: 900,
        },
      }),
    );
    expect(awsMocks.cognitoSend).toHaveBeenNthCalledWith(
      2,
      expect.objectContaining({
        input: {
          IdentityId: 'identity-1',
          Logins: { 'cognito-identity.amazonaws.com': 'identity-token' },
        },
      }),
    );
  });
});
