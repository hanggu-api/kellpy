import { Router } from 'express';
import { requireAuth } from '../lib/auth';
import { asyncHandler } from '../lib/asyncHandler';
import { CloudflareAiService } from '../lib/cloudflare_ai';

const router = Router();
const aiService = new CloudflareAiService();

router.get('/analyze', requireAuth, asyncHandler(async (req, res) => {
  const query = String(req.query.q ?? '').trim();
  if (query.length < 3) {
    res.status(400).json({ error: 'Query muito curta' });
    return;
  }
  const result = await aiService.analyzeQuery(query);
  res.json(result);
}));

router.get('/search', requireAuth, asyncHandler(async (req, res) => {
  const query = String(req.query.q ?? '').trim();
  const lat = Number(req.query.lat ?? -5.5266);
  const lng = Number(req.query.lng ?? -47.4777);
  const radius = Math.min(Number(req.query.radius ?? 30000), 50000);
  const result = await aiService.searchWithAi(query, lat, lng, radius);
  res.json(result);
}));

export default router;