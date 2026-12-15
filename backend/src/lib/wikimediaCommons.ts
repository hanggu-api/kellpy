export type CommonsIllustration = {
  pageId: number;
  imageUrl: string;
  title: string;
  artist: string;
  license: string;
  licenseUrl: string;
  sourceUrl: string;
};

type CommonsMetadataValue = { value?: string };
type CommonsImageInfo = {
  url?: string;
  thumburl?: string;
  descriptionurl?: string;
  mime?: string;
  extmetadata?: Record<string, CommonsMetadataValue | undefined>;
};

export type CommonsSearchResponse = {
  query?: {
    pages?: Record<
      string,
      { pageid?: number; title?: string; imageinfo?: CommonsImageInfo[] }
    >;
  };
};

function plainCommonsText(value: string | undefined): string {
  return (value ?? "")
    .replace(/<[^>]*>/g, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&quot;/gi, '"')
    .replace(/&#0?39;|&apos;/gi, "'")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&#(\d+);/g, (_, code: string) =>
      String.fromCodePoint(Number(code)),
    )
    .replace(/&#x([0-9a-f]+);/gi, (_, code: string) =>
      String.fromCodePoint(Number.parseInt(code, 16)),
    )
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 240);
}

function allowedCommonsLicense(
  license: string,
  licenseUrl: string,
  artist: string,
): boolean {
  const normalizedLicense = license.trim().toLowerCase();
  if (/\b(?:nc|nd)\b|non.?commercial|no.?derivatives/.test(normalizedLicense)) {
    return false;
  }
  if (/^(?:public domain|pdm)\b/.test(normalizedLicense)) return true;
  const isCreativeCommons = /^(?:cc0|cc by(?:-sa)?\s*[1-4](?:\.\d)?\b)/.test(
    normalizedLicense,
  );
  let parsedLicenseUrl: URL;
  try {
    parsedLicenseUrl = new URL(licenseUrl);
  } catch {
    return false;
  }
  return (
    isCreativeCommons &&
    artist.length > 0 &&
    parsedLicenseUrl.protocol === "https:" &&
    parsedLicenseUrl.hostname === "creativecommons.org"
  );
}

function supportedImageType(info: CommonsImageInfo): string | null {
  const declaredType = info.mime?.split(";")[0]?.trim().toLowerCase();
  if (
    declaredType &&
    ["image/jpeg", "image/png", "image/webp"].includes(declaredType)
  ) {
    return declaredType;
  }

  for (const candidate of [info.thumburl, info.url]) {
    if (!candidate) continue;
    try {
      const pathname = decodeURIComponent(new URL(candidate).pathname);
      const extension = pathname.match(/\.([a-z0-9]+)$/i)?.[1]?.toLowerCase();
      if (extension === "jpg" || extension === "jpeg") return "image/jpeg";
      if (extension === "png") return "image/png";
      if (extension === "webp") return "image/webp";
    } catch {
      continue;
    }
  }
  return null;
}

export function commonsImages(
  response: CommonsSearchResponse,
): CommonsIllustration[] {
  const images: CommonsIllustration[] = [];
  for (const [pageKey, page] of Object.entries(
    response.query?.pages ?? {},
  )) {
    const info = page.imageinfo?.[0];
    const pageId = Number.isSafeInteger(page.pageid)
      ? page.pageid!
      : Number(pageKey);
    if (
      !Number.isSafeInteger(pageId) ||
      pageId < 1 ||
      !info?.thumburl ||
      !info.descriptionurl ||
      !supportedImageType(info)
    ) {
      continue;
    }

    let imageUrl: URL;
    let sourceUrl: URL;
    try {
      imageUrl = new URL(info.thumburl);
      sourceUrl = new URL(info.descriptionurl);
    } catch {
      continue;
    }
    if (
      imageUrl.protocol !== "https:" ||
      !["thumb.wikimedia.org", "upload.wikimedia.org"].includes(
        imageUrl.hostname,
      ) ||
      sourceUrl.protocol !== "https:" ||
      sourceUrl.hostname !== "commons.wikimedia.org"
    ) {
      continue;
    }

    const metadata = info.extmetadata ?? {};
    const license = plainCommonsText(metadata.LicenseShortName?.value);
    const licenseUrl = plainCommonsText(metadata.LicenseUrl?.value);
    const artist = plainCommonsText(metadata.Artist?.value);
    if (!allowedCommonsLicense(license, licenseUrl, artist)) continue;

    const title = plainCommonsText(
      page.title?.replace(/^File:/i, "").replaceAll("_", " "),
    );
    if (!title) continue;
    images.push({
      pageId,
      imageUrl: imageUrl.toString(),
      title,
      artist,
      license,
      licenseUrl,
      sourceUrl: sourceUrl.toString(),
    });
    if (images.length === 20) break;
  }
  return images;
}
