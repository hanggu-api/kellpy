import app from './app';
import { CloudflareAiService } from './lib/cloudflare_ai';

export default {
  async fetch(request: Request, env: any, ctx: any): Promise<Response> {
    // Binding do Workers AI (wrangler.toml: [ai] binding = "AI") injetado
    // por requisição — em ambiente local (Express) o serviço cai para a
    // API REST da Cloudflare via CLOUDFLARE_ACCOUNT_ID/CLOUDFLARE_API_TOKEN.
    const aiService = new CloudflareAiService(env?.AI);
    const url = new URL(request.url);

    if (url.pathname === '/api/v1/ai/nlp') {
      const query = url.searchParams.get('q') ?? '';
      const lat = parseFloat(url.searchParams.get('lat') ?? '');
      const lng = parseFloat(url.searchParams.get('lng') ?? '');
      const radius = parseInt(url.searchParams.get('radius') ?? '30000', 10);

      if (!query || query.length < 3) {
        return new Response(JSON.stringify({ error: 'Query muito curta' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json' },
        });
      }

      try {
        const result = await aiService.searchWithAi(query, lat || -5.5266, lng || -47.4777, radius);
        return new Response(JSON.stringify(result), {
          status: 200,
          headers: { 'Content-Type': 'application/json' },
        });
      } catch (err: any) {
        return new Response(JSON.stringify({ error: err.message }), {
          status: 500,
          headers: { 'Content-Type': 'application/json' },
        });
      }
    }

    if (url.pathname === '/api/v1/ai/analyze') {
      const query = url.searchParams.get('q') ?? '';

      if (!query || query.length < 3) {
        return new Response(JSON.stringify({ error: 'Query muito curta' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json' },
        });
      }

      try {
        const result = await aiService.analyzeQuery(query);
        return new Response(JSON.stringify(result), {
          status: 200,
          headers: { 'Content-Type': 'application/json' },
        });
      } catch (err: any) {
        return new Response(JSON.stringify({ error: err.message }), {
          status: 500,
          headers: { 'Content-Type': 'application/json' },
        });
      }
    }

    return new Response(JSON.stringify({
      service: 'VeloDireto API',
      status: 'online',
      version: '1.0.0',
      message: 'Backend remoto rodando no Cloudflare Workers'
    }), {
      headers: { 'Content-Type': 'application/json' }
    });
  }
};