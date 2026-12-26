import { api } from './api';

export interface ManagedStore {
  id: string;
  status: string;
  name: string;
  description: string | null;
  whatsapp: string | null;
  website: string | null;
  address: string;
  city: string;
  state: string;
  brandColor: string;
  bookingEnabled: boolean;
  pickupEnabled: boolean;
  deliveryEnabled: boolean;
  deliveryFeeCents: number;
  deliveryFeeMode: 'FIXED' | 'ABSORB_UP_TO_DISTANCE';
  deliveryFreeDistanceMeters: number;
  hasPreparedFoodMenu: boolean;
}

export interface StoreCategory {
  id: string;
  name: string;
  order: number;
  active: boolean;
  productCount: number;
}

export interface SavedStoreCategory {
  id: string;
  name: string;
  order: number;
  active: boolean;
}

export interface StoreProduct {
  id: string;
  categoryId: string | null;
  name: string;
  description: string | null;
  priceCents: number;
  imageUrl: string | null;
  featured: boolean;
  active: boolean;
  trackInventory: boolean;
  stockQuantity: number;
  compareAtPriceCents: number | null;
}

export interface StoreOrder {
  id: string;
  status: string;
  totalCents: number;
  deliveryMethod: string;
  createdAt: string;
  customerName: string;
  items: Array<{ productName: string; quantity: number }>;
}

export interface StoreAppointment {
  id: string;
  date: string;
  startTime: string;
  endTime: string;
  status: string;
  customerName: string;
  serviceName: string;
  professionalName: string | null;
}

export interface StoreService {
  id: string;
  name: string;
  description: string | null;
  priceCents: number;
  durationMinutes: number;
  professionalId: string | null;
  professionalName: string | null;
  active: boolean;
}

export interface StoreProfessional {
  id: string;
  name: string;
  role: string;
  active: boolean;
}

export interface StoreAvailabilitySlot {
  id: string;
  date: string;
  startTime: string;
  endTime: string;
  status: string;
  serviceName: string | null;
  professionalName: string | null;
}

export interface UniversalCatalogCategory {
  id: string;
  parentId: string | null;
  storeId: string | null;
  name: string;
  slug: string;
  path: string;
  status: string;
}

export interface UniversalCatalogAttribute {
  id: string;
  categoryId: string;
  key: string;
  name: string;
  valueType: string;
  unit: string | null;
  required: number | boolean;
  multiple: number | boolean;
  variant: number | boolean;
}

function storePath(storeId: string, resource = '') {
  return `/provider/stores/${encodeURIComponent(storeId)}${resource ? `/${resource}` : ''}`;
}

export function listUniversalCatalogCategories(storeId: string) {
  return api.get<{ items: UniversalCatalogCategory[] }>(`/catalog/categories?storeId=${encodeURIComponent(storeId)}`)
    .then((result) => result.items);
}

export function listUniversalCatalogAttributes(categoryId: string) {
  return api.get<{ items: UniversalCatalogAttribute[] }>(`/catalog/categories/${encodeURIComponent(categoryId)}/attributes`)
    .then((result) => result.items);
}

export function createUniversalCatalogProduct(values: Record<string, unknown>) {
  return api.post<{ id: string }>('/catalog/products', values);
}

export function createUniversalCatalogCategory(values: Record<string, unknown>) {
  return api.post<UniversalCatalogCategory>('/catalog/categories', values);
}

export function createUniversalCatalogAttribute(categoryId: string, values: Record<string, unknown>) {
  return api.post<UniversalCatalogAttribute>(`/catalog/categories/${encodeURIComponent(categoryId)}/attributes`, values);
}

export function createUniversalCatalogVariant(productId: string, values: Record<string, unknown>) {
  return api.post<{ id: string; name: string }>(`/catalog/products/${encodeURIComponent(productId)}/variants`, values);
}
export function updateUniversalCatalogVariant(variantId: string, values: Record<string, unknown>) {
  return api.patch(`/catalog/variants/${encodeURIComponent(variantId)}`, values);
}

export function createUniversalCatalogOffer(productId: string, values: Record<string, unknown>) {
  return api.post<{ id: string }>(`/catalog/products/${encodeURIComponent(productId)}/offers`, values);
}
export function updateUniversalCatalogOffer(offerId: string, values: Record<string, unknown>) {
  return api.patch(`/catalog/offers/${encodeURIComponent(offerId)}`, values);
}

export function updateUniversalCatalogInventory(offerId: string, values: Record<string, unknown>) {
  return api.put(`/catalog/offers/${encodeURIComponent(offerId)}/inventory`, values);
}

export function listUniversalCatalogInventoryMovements(offerId: string) {
  return api.get<{ items: Array<{ id: string; movementType: string; quantityDelta: number; quantityBefore: number; quantityAfter: number; reason: string | null; createdAt: string }> }>(
    `/catalog/offers/${encodeURIComponent(offerId)}/inventory/movements`,
  ).then((result) => result.items);
}

export function createUniversalCatalogInventoryMovement(offerId: string, values: Record<string, unknown>) {
  return api.post(`/catalog/offers/${encodeURIComponent(offerId)}/inventory/movements`, values);
}

export function reserveUniversalCatalogOffer(offerId: string, quantity: number) {
  return api.post<{ id: string; expiresAt: string }>(`/catalog/offers/${encodeURIComponent(offerId)}/reservations`, { quantity });
}

export interface UniversalCatalogProduct {
  id: string;
  storeId: string;
  categoryId: string;
  name: string;
  slug: string;
  description: string | null;
  brand: string | null;
  manufacturer: string | null;
  condition: string;
  status: string;
}

export function listUniversalCatalogProducts(storeId: string) {
  return api.get<{ items: UniversalCatalogProduct[] }>(`/catalog/products?storeId=${encodeURIComponent(storeId)}`)
    .then((result) => result.items);
}

export function updateUniversalCatalogProduct(productId: string, values: Record<string, unknown>) {
  return api.patch<UniversalCatalogProduct>(`/catalog/products/${encodeURIComponent(productId)}`, values);
}

export interface UniversalCatalogProductDetails {
  product: UniversalCatalogProduct;
  variants: Array<{ id: string; name: string; sku: string | null }>;
  offers: Array<{ id: string; variantId: string | null; priceCents: number; status: string; quantity: number; reservedQuantity: number }>;
}

export function getUniversalCatalogProduct(productId: string) {
  return api.get<UniversalCatalogProductDetails>(`/catalog/products/${encodeURIComponent(productId)}`);
}

export interface VehicleListing {
  id: string;
  storeId: string;
  category: string;
  condition: string;
  status: string;
  title: string;
  description: string | null;
  brand: string | null;
  model: string | null;
  priceCents: number;
  city: string;
  state: string;
  electric: number | boolean;
  fuelType: string | null;
  powerValue: number | null;
  powerUnit: string | null;
  mileageKm: number | null;
  color: string | null;
}

export function listVehicleListings(storeId: string) {
  return api.get<{ items: VehicleListing[] }>(`/catalog/vehicle-listings?storeId=${encodeURIComponent(storeId)}`).then((result) => result.items);
}

export function getPublicVehicleListing(vehicleId: string) {
  return api.get<{ listing: VehicleListing }>(`/catalog/vehicle-listings/${encodeURIComponent(vehicleId)}`);
}

export function createVehicleListing(values: Record<string, unknown>) {
  return api.post<{ id: string; status: string }>('/catalog/vehicle-listings', values);
}

export function updateVehicleListing(id: string, values: Record<string, unknown>) {
  return api.patch(`/catalog/vehicle-listings/${encodeURIComponent(id)}`, values);
}

export function listManagedStores() {
  return api.get<ManagedStore[]>('/provider/stores');
}

export function saveManagedStore(storeId: string, values: Partial<ManagedStore>) {
  return api.patch<ManagedStore>(storePath(storeId), values);
}

export function listStoreCategories(storeId: string) {
  return api.get<StoreCategory[]>(storePath(storeId, 'categories'));
}

export function saveStoreCategory(storeId: string, values: {
  id?: string;
  name: string;
  order: number;
  active: boolean;
}) {
  const { id, ...payload } = values;
  return id
    ? api.patch<SavedStoreCategory>(storePath(storeId, `categories/${encodeURIComponent(id)}`), payload)
    : api.post<SavedStoreCategory>(storePath(storeId, 'categories'), payload);
}

export function listStoreProducts(storeId: string) {
  return api.get<StoreProduct[]>(storePath(storeId, 'products'));
}

export function saveStoreProduct(storeId: string, productId: string | null, values: {
  categoryId: string | null;
  name: string;
  description: string | null;
  priceCents: number;
  imageUrl: string | null;
  featured: boolean;
  active: boolean;
  trackInventory: boolean;
  stockQuantity: number;
  compareAtPriceCents: number | null;
}) {
  return productId
    ? api.patch<StoreProduct>(storePath(storeId, `products/${encodeURIComponent(productId)}`), values)
    : api.post<StoreProduct>(storePath(storeId, 'products'), values);
}

export function listStoreOrders(storeId: string) {
  return api.get<StoreOrder[]>(storePath(storeId, 'orders'));
}

export function updateStoreOrderStatus(storeId: string, orderId: string, status: string) {
  return api.patch(storePath(storeId, `orders/${encodeURIComponent(orderId)}`), { status });
}

export function dispatchStoreOrder(storeId: string, orderId: string) {
  return api.post(storePath(storeId, `orders/${encodeURIComponent(orderId)}/dispatch`));
}

export function listStoreAppointments(storeId: string) {
  return api.get<StoreAppointment[]>(storePath(storeId, 'appointments'));
}

export function decideStoreAppointment(
  storeId: string,
  appointmentId: string,
  status: 'CONFIRMED' | 'REJECTED',
) {
  return api.patch(storePath(storeId, `appointments/${encodeURIComponent(appointmentId)}`), { status });
}

export function listStoreServices(storeId: string) {
  return api.get<Array<Omit<StoreService, 'active'> & { active: boolean | number }>>(
    storePath(storeId, 'services'),
  ).then((services) => services.map((service) => ({ ...service, active: Boolean(service.active) })));
}

export function createStoreService(storeId: string, values: {
  name: string;
  description: string;
  priceCents: number;
  durationMinutes: number;
  professionalId: string | null;
}) {
  return api.post<StoreService>(storePath(storeId, 'services'), values);
}

export function listStoreProfessionals(storeId: string) {
  return api.get<Array<Omit<StoreProfessional, 'active'> & { active: boolean | number }>>(
    storePath(storeId, 'professionals'),
  ).then((professionals) => professionals.map((professional) => ({
    ...professional,
    active: Boolean(professional.active),
  })));
}

export function createStoreProfessional(storeId: string, values: {
  name: string;
  role: string;
  bio: string;
}) {
  return api.post<StoreProfessional>(storePath(storeId, 'professionals'), values);
}

export function listStoreAvailability(storeId: string, date: string) {
  return api.get<StoreAvailabilitySlot[]>(
    `${storePath(storeId, 'availability')}?date=${encodeURIComponent(date)}`,
  );
}

export function createStoreAvailability(storeId: string, values: {
  date: string;
  startTime: string;
  endTime: string;
  serviceId: string | null;
  professionalId: string | null;
}) {
  return api.post<StoreAvailabilitySlot>(storePath(storeId, 'availability'), values);
}
