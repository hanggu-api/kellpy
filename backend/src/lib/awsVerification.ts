import { CreateFaceLivenessSessionCommand, GetFaceLivenessSessionResultsCommand, RekognitionClient } from '@aws-sdk/client-rekognition';
import {
  CognitoIdentityClient,
  GetCredentialsForIdentityCommand,
  GetOpenIdTokenForDeveloperIdentityCommand,
} from '@aws-sdk/client-cognito-identity';
import {
  GetObjectCommand,
  HeadObjectCommand,
  PutObjectCommand,
  S3Client,
  S3ServiceException,
} from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { randomUUID } from 'crypto';

const region = process.env.AWS_REGION?.trim();
const bucket = process.env.VERIFICATION_S3_BUCKET?.trim();
const identityPoolId = process.env.COGNITO_IDENTITY_POOL_ID?.trim();
const developerProviderName = process.env.COGNITO_DEVELOPER_PROVIDER_NAME?.trim() || 'velodireto.local';

export const verificationConfigured = Boolean(region && bucket);
export const livenessCredentialsConfigured = Boolean(region && identityPoolId);

const rekognition = region ? new RekognitionClient({ region }) : null;
const s3 = region ? new S3Client({ region }) : null;
const cognitoIdentity = region ? new CognitoIdentityClient({ region }) : null;

export type TemporaryLivenessCredentials = {
  accessKeyId: string;
  secretAccessKey: string;
  sessionToken: string;
  expiration: string;
  region: string;
};

export async function createLivenessSession(clientRequestToken: string): Promise<string> {
  if (!rekognition) throw new Error('AWS_REGION nao configurada');
  const response = await rekognition.send(new CreateFaceLivenessSessionCommand({
    ClientRequestToken: clientRequestToken,
    Settings: { AuditImagesLimit: 0 },
  }));
  if (!response.SessionId) throw new Error('AWS nao retornou uma sessao de liveness');
  return response.SessionId;
}

export async function getLivenessResult(sessionId: string) {
  if (!rekognition) throw new Error('AWS_REGION nao configurada');
  return rekognition.send(new GetFaceLivenessSessionResultsCommand({ SessionId: sessionId }));
}

/**
 * Troca o usuario autenticado por credenciais STS de curta duracao.
 * Essas credenciais sao entregues somente ao cliente autenticado e nunca
 * ficam persistidas, logadas ou embutidas no aplicativo.
 */
export async function getTemporaryLivenessCredentials(userId: string): Promise<TemporaryLivenessCredentials> {
  if (!cognitoIdentity || !region || !identityPoolId) {
    throw new Error('Identity Pool Cognito nao configurado');
  }

  const tokenResponse = await cognitoIdentity.send(new GetOpenIdTokenForDeveloperIdentityCommand({
    IdentityPoolId: identityPoolId,
    Logins: { [developerProviderName]: userId },
    TokenDuration: 900,
  }));
  if (!tokenResponse.IdentityId || !tokenResponse.Token) {
    throw new Error('Cognito nao retornou uma identidade temporaria');
  }

  const credentialsResponse = await cognitoIdentity.send(new GetCredentialsForIdentityCommand({
    IdentityId: tokenResponse.IdentityId,
    // O emissor do token OpenID e o provedor aceito no enhanced flow.
    Logins: { 'cognito-identity.amazonaws.com': tokenResponse.Token },
  }));
  const credentials = credentialsResponse.Credentials;
  if (!credentials?.AccessKeyId || !credentials.SecretKey || !credentials.SessionToken || !credentials.Expiration) {
    throw new Error('Cognito nao retornou credenciais temporarias completas');
  }

  return {
    accessKeyId: credentials.AccessKeyId,
    secretAccessKey: credentials.SecretKey,
    sessionToken: credentials.SessionToken,
    expiration: credentials.Expiration.toISOString(),
    region,
  };
}

export async function createUploadUrl(input: {
  userId: string;
  type: string;
  contentType: string;
  sizeBytes: number;
}) {
  if (!s3 || !bucket) throw new Error('S3 de verificacao nao configurado');
  const key = `verification/${input.userId}/${input.type.toLowerCase()}/${randomUUID()}`;
  const command = new PutObjectCommand({
    Bucket: bucket,
    Key: key,
    ContentType: input.contentType,
    ContentLength: input.sizeBytes,
    ServerSideEncryption: 'AES256',
  });
  return {
    key,
    uploadUrl: await getSignedUrl(s3, command, {
      expiresIn: 600,
      signableHeaders: new Set(['content-type']),
    }),
  };
}

export async function verifyVerificationAsset(input: {
  s3Key: string;
  contentType: string;
  sizeBytes: number;
}): Promise<boolean> {
  if (!s3 || !bucket) throw new Error('S3 de verificacao nao configurado');
  try {
    const object = await s3.send(new HeadObjectCommand({ Bucket: bucket, Key: input.s3Key }));
    return object.ContentLength === input.sizeBytes && object.ContentType === input.contentType;
  } catch (error) {
    if (error instanceof S3ServiceException && error.$metadata.httpStatusCode === 404) {
      return false;
    }
    throw error;
  }
}

export async function getVerificationAssetBytes(input: {
  s3Key: string;
  contentType: string;
  sizeBytes: number;
  maxBytes: number;
}): Promise<Buffer | null> {
  if (!s3 || !bucket) throw new Error('S3 de verificacao nao configurado');
  if (input.sizeBytes > input.maxBytes) return null;

  try {
    const object = await s3.send(new GetObjectCommand({ Bucket: bucket, Key: input.s3Key }));
    if (object.ContentLength !== input.sizeBytes || object.ContentType !== input.contentType || !object.Body) {
      return null;
    }
    const bytes = await object.Body.transformToByteArray();
    if (bytes.byteLength !== input.sizeBytes || bytes.byteLength > input.maxBytes) return null;
    return Buffer.from(bytes);
  } catch (error) {
    if (error instanceof S3ServiceException && error.$metadata.httpStatusCode === 404) {
      return null;
    }
    throw error;
  }
}

export async function createVerificationAssetDownloadUrl(input: {
  s3Key: string;
  contentType: string;
}): Promise<string> {
  if (!s3 || !bucket) throw new Error('S3 de verificacao nao configurado');
  return getSignedUrl(
    s3,
    new GetObjectCommand({
      Bucket: bucket,
      Key: input.s3Key,
      ResponseContentType: input.contentType,
      ResponseContentDisposition: 'inline',
    }),
    { expiresIn: 60 },
  );
}
