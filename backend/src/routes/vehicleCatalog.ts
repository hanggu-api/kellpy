import { Router } from 'express';
import { asyncHandler } from '../lib/asyncHandler';
import {
  vehicleBrandsByType,
  vehicleColors,
  vehicleModelsByBrand,
  vehicleYears,
} from '../lib/vehicleCatalog';

const router = Router();

// Catálogo público — alimenta os dropdowns de marca/modelo/cor/ano no app.
// Sem auth: os mesmos dados vivem no bundle do Flutter como fallback offline.
router.get('/', asyncHandler(async (_req, res) => {
  res.json({
    brandsByType: vehicleBrandsByType,
    modelsByBrand: vehicleModelsByBrand,
    colors: vehicleColors,
    years: vehicleYears(),
  });
}));

export default router;
