export type CatalogValueType =
  | 'TEXT'
  | 'LONG_TEXT'
  | 'INTEGER'
  | 'DECIMAL'
  | 'MONEY'
  | 'BOOLEAN'
  | 'DATE'
  | 'ENUM'
  | 'MULTI_ENUM'
  | 'MEASURE'
  | 'WEIGHT'
  | 'DIMENSION'
  | 'JSON';

export type CatalogStatus = 'DRAFT' | 'ACTIVE' | 'ARCHIVED';
export type CatalogCondition = 'NEW' | 'USED' | 'REFURBISHED' | 'OPEN_BOX';

export interface CatalogCategory {
  id: string;
  parentId: string | null;
  storeId: string | null;
  name: string;
  slug: string;
  path: string;
  status: CatalogStatus;
  source: 'SYSTEM' | 'IMPORTED' | 'CUSTOM';
}

export interface CatalogAttributeDefinition {
  id: string;
  categoryId: string;
  key: string;
  name: string;
  valueType: CatalogValueType;
  unit: string | null;
  required: boolean;
  multiple: boolean;
  variant: boolean;
  filterable: boolean;
  searchable: boolean;
  position: number;
  validation: string | null;
}

export interface CatalogProduct {
  id: string;
  storeId: string;
  categoryId: string;
  name: string;
  slug: string;
  description: string | null;
  brand: string | null;
  manufacturer: string | null;
  condition: CatalogCondition;
  status: CatalogStatus;
}

export interface CatalogVariant {
  id: string;
  productId: string;
  sku: string | null;
  name: string;
  priceCents: number | null;
  weightGrams: number | null;
  dimensions: Record<string, number> | null;
  active: boolean;
}

export interface CatalogOffer {
  id: string;
  productId: string;
  variantId: string | null;
  storeId: string;
  sku: string | null;
  priceCents: number;
  compareAtPriceCents: number | null;
  status: 'ACTIVE' | 'INACTIVE' | 'SUSPENDED';
}

export interface CatalogValidationIssue {
  code: string;
  field: string;
  message: string;
  severity: 'ERROR' | 'WARNING';
}
