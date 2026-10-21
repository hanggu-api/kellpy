import { createHash } from 'node:crypto';
import Stripe from 'stripe';
import { VerificationAssetType } from '@prisma/client';
import { config } from './config';
import { getVerificationAssetBytes } from './verificationStorage';
import { decryptConnectProfile } from './connectProfileEncryption';
import { STRIPE_CONNECT_DOCUMENT_CONSENT_VERSION } from './connectProfileConsent';
import { getStripe } from './stripe';

const maxIdentityDocumentBytes = 10 * 1024 * 1024;
const stripeV2ApiOptions = { apiVersion: '2026-09-30.preview' as const };

export type ConnectIdentityAsset = {
  id: string;
  type: VerificationAssetType;
  s3Key: string;
  contentType: string;
  sizeBytes: number;
};

export type ConnectIdentityDocumentSyncResult =
  | { status: 'not_required'; requirementsDue: string[] }
  | { status: 'consent_required'; requirementsDue: string[] }
  | { status: 'assets_missing'; requirementsDue: string[] }
  | { status: 'stripe_error' }
  | { status: 'storage_error' }
  | { status: 'submitted'; requirementsDue: string[] };

export class ConnectDocumentStorageError extends Error {
  constructor(cause: unknown) {
    super('Não foi possível ler os documentos no armazenamento privado', { cause });
    this.name = 'ConnectDocumentStorageError';
  }
}

type EncryptedProfileConsent = {
  stripeDocumentConsentVersion?: string;
};

function v2Requirements(account: Stripe.V2.Core.Account): string[] {
  return account.requirements?.entries
    ?.filter((entry) => entry.awaiting_action_from === 'user')
    .map((entry) => entry.description) ?? [];
}

function requiresIdentityDocument(requirements: string[]): boolean {
  return requirements.some((requirement) =>
    /(?:^|[._])primary_verification(?:$|[._])|individual\.verification\.document(?:$|[._])/i.test(requirement),
  );
}

function fileExtension(contentType: string): string {
  if (contentType === 'image/jpeg') return 'jpg';
  if (contentType === 'image/png') return 'png';
  if (contentType === 'application/pdf') return 'pdf';
  throw new Error('Formato de documento de identidade não aceito pela Stripe');
}

function idempotencyKey(providerId: string, asset: ConnectIdentityAsset): string {
  const hash = createHash('sha256').update(`${asset.id}:${asset.s3Key}`).digest('hex');
  return `provider:${providerId}:identity:${asset.type.toLowerCase()}:${hash}`;
}

export async function syncConnectIdentityDocuments(input: {
  providerId: string;
  accountId: string;
  encryptedProfile: string | null;
  assets: ConnectIdentityAsset[];
}): Promise<ConnectIdentityDocumentSyncResult> {
  if (!config.stripeSecretKey) throw new Error('Stripe não está configurado');
  const stripe = getStripe();
  const useAccountsV2 = config.stripeSecretKey.startsWith('sk_test_');

  let requirementsDue: string[];
  if (useAccountsV2) {
    const account = await stripe.v2.core.accounts.retrieve(input.accountId, {
      include: ['requirements'],
    }, stripeV2ApiOptions);
    requirementsDue = v2Requirements(account);
  } else {
    const account = await stripe.accounts.retrieve(input.accountId);
    requirementsDue = account.requirements?.currently_due ?? [];
  }

  if (!requiresIdentityDocument(requirementsDue)) {
    return { status: 'not_required', requirementsDue };
  }
  if (!input.encryptedProfile || !/^[a-f\d]{64}$/i.test(config.stripeConnectDataEncryptionKey ?? '')) {
    return { status: 'consent_required', requirementsDue };
  }

  const consent = decryptConnectProfile<EncryptedProfileConsent>(input.encryptedProfile);
  if (consent.stripeDocumentConsentVersion !== STRIPE_CONNECT_DOCUMENT_CONSENT_VERSION) {
    return { status: 'consent_required', requirementsDue };
  }

  const front = input.assets.find((asset) => asset.type === VerificationAssetType.ID_FRONT);
  const back = input.assets.find((asset) => asset.type === VerificationAssetType.ID_BACK);
  if (!front || !back) return { status: 'assets_missing', requirementsDue };

  let frontBytes: Buffer | null;
  let backBytes: Buffer | null;
  try {
    [frontBytes, backBytes] = await Promise.all([front, back].map((asset) =>
      getVerificationAssetBytes({
        s3Key: asset.s3Key,
        contentType: asset.contentType,
        sizeBytes: asset.sizeBytes,
        maxBytes: maxIdentityDocumentBytes,
      }),
    ));
  } catch (error) {
    throw new ConnectDocumentStorageError(error);
  }
  if (!frontBytes || !backBytes) return { status: 'assets_missing', requirementsDue };

  const purpose = useAccountsV2 ? 'identity_document' : 'additional_verification';
  const [frontFile, backFile] = await Promise.all(
    [front, back].map(async (asset, index) => {
      const bytes = index === 0 ? frontBytes : backBytes;
      return stripe.files.create({
        purpose,
        file: {
          data: bytes,
          name: `identity-${asset.type === VerificationAssetType.ID_FRONT ? 'front' : 'back'}.${fileExtension(asset.contentType)}`,
          type: asset.contentType,
        },
      }, {
        stripeAccount: input.accountId,
        idempotencyKey: idempotencyKey(input.providerId, asset),
      });
    }),
  );

  if (useAccountsV2) {
    await stripe.v2.core.accounts.update(input.accountId, {
      identity: {
        individual: {
          documents: {
            primary_verification: {
              type: 'front_back',
              front_back: { front: frontFile.id, back: backFile.id },
            },
          },
        },
      },
      include: ['identity', 'requirements'],
    }, {
      ...stripeV2ApiOptions,
      idempotencyKey: `provider:${input.providerId}:identity-documents:${frontFile.id}:${backFile.id}`,
    });
  } else {
    await stripe.accounts.update(input.accountId, {
      individual: {
        verification: {
          document: { front: frontFile.id, back: backFile.id },
        },
      },
    }, {
      idempotencyKey: `provider:${input.providerId}:identity-documents:${frontFile.id}:${backFile.id}`,
    });
  }

  return { status: 'submitted', requirementsDue };
}
