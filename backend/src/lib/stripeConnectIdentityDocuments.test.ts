import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { VerificationAssetType } from '@prisma/client';

const connectDocumentsMock = vi.hoisted(() => ({
  config: {
    stripeSecretKey: 'sk_test_example',
    stripeConnectDataEncryptionKey: 'a'.repeat(64),
  },
  getVerificationAssetBytes: vi.fn(),
  stripe: {
    files: { create: vi.fn() },
    accounts: { retrieve: vi.fn(), update: vi.fn() },
    v2: { core: { accounts: { retrieve: vi.fn(), update: vi.fn() } } },
  },
}));

vi.mock('./config', () => ({ config: connectDocumentsMock.config }));
vi.mock('./verificationStorage', () => ({
  getVerificationAssetBytes: connectDocumentsMock.getVerificationAssetBytes,
}));
vi.mock('./stripe', () => ({ getStripe: () => connectDocumentsMock.stripe }));

import { encryptConnectProfile } from './connectProfileEncryption';
import { STRIPE_CONNECT_DOCUMENT_CONSENT_VERSION } from './connectProfileConsent';
import { syncConnectIdentityDocuments } from './stripeConnectIdentityDocuments';

const assets = [
  {
    id: 'asset-front',
    type: VerificationAssetType.ID_FRONT,
    s3Key: 'verification/provider/id_front/front-key',
    contentType: 'image/jpeg',
    sizeBytes: 128,
  },
  {
    id: 'asset-back',
    type: VerificationAssetType.ID_BACK,
    s3Key: 'verification/provider/id_back/back-key',
    contentType: 'image/jpeg',
    sizeBytes: 128,
  },
];

const encryptedConsent = () => encryptConnectProfile({
  stripeDocumentConsentVersion: STRIPE_CONNECT_DOCUMENT_CONSENT_VERSION,
});

beforeEach(() => {
  connectDocumentsMock.config.stripeSecretKey = 'sk_test_example';
  connectDocumentsMock.config.stripeConnectDataEncryptionKey = 'a'.repeat(64);
  connectDocumentsMock.stripe.files.create
    .mockResolvedValueOnce({ id: 'file_front' })
    .mockResolvedValueOnce({ id: 'file_back' });
  connectDocumentsMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
    requirements: { entries: [] },
  });
  connectDocumentsMock.stripe.accounts.retrieve.mockResolvedValue({
    requirements: { currently_due: [] },
  });
  connectDocumentsMock.getVerificationAssetBytes
    .mockResolvedValueOnce(Buffer.from('front'))
    .mockResolvedValueOnce(Buffer.from('back'));
});

afterEach(() => vi.clearAllMocks());

describe('Stripe Connect identity document sync', () => {
  it('does not read or send S3 documents when Stripe has no identity document requirement', async () => {
    const result = await syncConnectIdentityDocuments({
      providerId: 'provider-1',
      accountId: 'acct_v2',
      encryptedProfile: encryptedConsent(),
      assets,
    });

    expect(result).toEqual({ status: 'not_required', requirementsDue: [] });
    expect(connectDocumentsMock.getVerificationAssetBytes).not.toHaveBeenCalled();
    expect(connectDocumentsMock.stripe.files.create).not.toHaveBeenCalled();
  });

  it('requires the current explicit consent before reading documents from S3', async () => {
    connectDocumentsMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      requirements: {
        entries: [{
          awaiting_action_from: 'user',
          description: 'identity.individual.documents.primary_verification',
        }],
      },
    });

    const result = await syncConnectIdentityDocuments({
      providerId: 'provider-1',
      accountId: 'acct_v2',
      encryptedProfile: encryptConnectProfile({}),
      assets,
    });

    expect(result.status).toBe('consent_required');
    expect(connectDocumentsMock.getVerificationAssetBytes).not.toHaveBeenCalled();
    expect(connectDocumentsMock.stripe.files.create).not.toHaveBeenCalled();
  });

  it('uploads and attaches only requested identity documents on an Accounts v2 test account', async () => {
    connectDocumentsMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      requirements: {
        entries: [{
          awaiting_action_from: 'user',
          description: 'identity.individual.documents.primary_verification',
        }],
      },
    });

    const result = await syncConnectIdentityDocuments({
      providerId: 'provider-1',
      accountId: 'acct_v2',
      encryptedProfile: encryptedConsent(),
      assets,
    });

    expect(result).toMatchObject({ status: 'submitted' });
    expect(connectDocumentsMock.getVerificationAssetBytes).toHaveBeenCalledTimes(2);
    expect(connectDocumentsMock.stripe.files.create).toHaveBeenNthCalledWith(
      1,
      expect.objectContaining({
        purpose: 'identity_document',
        file: expect.objectContaining({ name: 'identity-front.jpg', type: 'image/jpeg' }),
      }),
      expect.objectContaining({
        stripeAccount: 'acct_v2',
        idempotencyKey: expect.stringMatching(/^provider:provider-1:identity:id_front:/),
      }),
    );
    expect(connectDocumentsMock.stripe.files.create).toHaveBeenNthCalledWith(
      2,
      expect.objectContaining({
        purpose: 'identity_document',
        file: expect.objectContaining({ name: 'identity-back.jpg', type: 'image/jpeg' }),
      }),
      expect.objectContaining({
        stripeAccount: 'acct_v2',
        idempotencyKey: expect.stringMatching(/^provider:provider-1:identity:id_back:/),
      }),
    );
    expect(connectDocumentsMock.stripe.v2.core.accounts.update).toHaveBeenCalledWith(
      'acct_v2',
      expect.objectContaining({
        identity: {
          individual: {
            documents: {
              primary_verification: {
                type: 'front_back',
                front_back: { front: 'file_front', back: 'file_back' },
              },
            },
          },
        },
      }),
      expect.objectContaining({ idempotencyKey: 'provider:provider-1:identity-documents:file_front:file_back' }),
    );
  });

  it('uses the legacy individual document fields for an Accounts v1 account', async () => {
    connectDocumentsMock.config.stripeSecretKey = 'sk_live_example';
    connectDocumentsMock.stripe.accounts.retrieve.mockResolvedValue({
      requirements: { currently_due: ['individual.verification.document'] },
    });

    const result = await syncConnectIdentityDocuments({
      providerId: 'provider-1',
      accountId: 'acct_v1',
      encryptedProfile: encryptedConsent(),
      assets,
    });

    expect(result.status).toBe('submitted');
    expect(connectDocumentsMock.stripe.files.create).toHaveBeenNthCalledWith(
      1,
      expect.objectContaining({ purpose: 'additional_verification' }),
      expect.objectContaining({ stripeAccount: 'acct_v1' }),
    );
    expect(connectDocumentsMock.stripe.accounts.update).toHaveBeenCalledWith(
      'acct_v1',
      { individual: { verification: { document: { front: 'file_front', back: 'file_back' } } } },
      expect.objectContaining({ idempotencyKey: expect.any(String) }),
    );
  });

  it('does not upload if either identity object is missing from private S3', async () => {
    connectDocumentsMock.stripe.v2.core.accounts.retrieve.mockResolvedValue({
      requirements: {
        entries: [{
          awaiting_action_from: 'user',
          description: 'identity.individual.documents.primary_verification',
        }],
      },
    });
    connectDocumentsMock.getVerificationAssetBytes
      .mockReset()
      .mockResolvedValueOnce(Buffer.from('front'))
      .mockResolvedValueOnce(null);

    const result = await syncConnectIdentityDocuments({
      providerId: 'provider-1',
      accountId: 'acct_v2',
      encryptedProfile: encryptedConsent(),
      assets,
    });

    expect(result.status).toBe('assets_missing');
    expect(connectDocumentsMock.stripe.files.create).not.toHaveBeenCalled();
  });
});
