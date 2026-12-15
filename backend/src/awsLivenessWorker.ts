import {
  CognitoIdentityClient,
  GetCredentialsForIdentityCommand,
  GetOpenIdTokenForDeveloperIdentityCommand,
} from '@aws-sdk/client-cognito-identity';
import {
  CreateFaceLivenessSessionCommand,
  GetFaceLivenessSessionResultsCommand,
  RekognitionClient,
} from '@aws-sdk/client-rekognition';

export interface AwsLivenessEnv {
  AWS_REGION?: string;
  AWS_ACCESS_KEY_ID?: string;
  AWS_SECRET_ACCESS_KEY?: string;
  AWS_SESSION_TOKEN?: string;
  COGNITO_IDENTITY_POOL_ID?: string;
  COGNITO_DEVELOPER_PROVIDER_NAME?: string;
}

export interface TemporaryLivenessCredentials {
  accessKeyId: string;
  secretAccessKey: string;
  sessionToken: string;
  expiration: string;
  region: string;
}

function awsConfig(env: AwsLivenessEnv) {
  const region = env.AWS_REGION?.trim();
  const accessKeyId = env.AWS_ACCESS_KEY_ID?.trim();
  const secretAccessKey = env.AWS_SECRET_ACCESS_KEY?.trim();
  if (!region || !accessKeyId || !secretAccessKey) return null;

  const credentials = env.AWS_SESSION_TOKEN?.trim()
    ? { accessKeyId, secretAccessKey, sessionToken: env.AWS_SESSION_TOKEN.trim() }
    : { accessKeyId, secretAccessKey };
  return { region, credentials };
}

export function livenessConfigured(env: AwsLivenessEnv): boolean {
  return awsConfig(env) !== null;
}

export function livenessCredentialsConfigured(env: AwsLivenessEnv): boolean {
  return livenessConfigured(env) && Boolean(env.COGNITO_IDENTITY_POOL_ID?.trim());
}

export async function createLivenessSession(
  env: AwsLivenessEnv,
  clientRequestToken: string,
): Promise<string> {
  const config = awsConfig(env);
  if (!config) throw new Error('AWS liveness credentials are not configured');

  const response = await new RekognitionClient(config).send(
    new CreateFaceLivenessSessionCommand({
      ClientRequestToken: clientRequestToken,
      Settings: { AuditImagesLimit: 0 },
    }),
  );
  if (!response.SessionId) throw new Error('AWS did not return a liveness session');
  return response.SessionId;
}

export async function getLivenessResult(
  env: AwsLivenessEnv,
  sessionId: string,
): Promise<{ Status?: string; Confidence?: number }> {
  const config = awsConfig(env);
  if (!config) throw new Error('AWS liveness credentials are not configured');
  return new RekognitionClient(config).send(
    new GetFaceLivenessSessionResultsCommand({ SessionId: sessionId }),
  );
}

export async function getTemporaryLivenessCredentials(
  env: AwsLivenessEnv,
  userId: string,
): Promise<TemporaryLivenessCredentials> {
  const config = awsConfig(env);
  const identityPoolId = env.COGNITO_IDENTITY_POOL_ID?.trim();
  if (!config || !identityPoolId) {
    throw new Error('Cognito liveness credentials are not configured');
  }

  const client = new CognitoIdentityClient(config);
  const tokenResponse = await client.send(
    new GetOpenIdTokenForDeveloperIdentityCommand({
      IdentityPoolId: identityPoolId,
      Logins: {
        [env.COGNITO_DEVELOPER_PROVIDER_NAME?.trim() || 'velodireto.local']: userId,
      },
      TokenDuration: 900,
    }),
  );
  if (!tokenResponse.IdentityId || !tokenResponse.Token) {
    throw new Error('Cognito did not return a temporary identity');
  }

  const credentialsResponse = await client.send(
    new GetCredentialsForIdentityCommand({
      IdentityId: tokenResponse.IdentityId,
      Logins: { 'cognito-identity.amazonaws.com': tokenResponse.Token },
    }),
  );
  const credentials = credentialsResponse.Credentials;
  if (
    !credentials?.AccessKeyId ||
    !credentials.SecretKey ||
    !credentials.SessionToken ||
    !credentials.Expiration
  ) {
    throw new Error('Cognito did not return complete temporary credentials');
  }

  return {
    accessKeyId: credentials.AccessKeyId,
    secretAccessKey: credentials.SecretKey,
    sessionToken: credentials.SessionToken,
    expiration: credentials.Expiration.toISOString(),
    region: config.region,
  };
}
