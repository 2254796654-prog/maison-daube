/**
 * Maison d'Aube — B站开播状态实时代理（Cloudflare Worker）
 *
 * 用途：浏览器直连 api.live.bilibili.com 会被 CORS 拦截，
 * 把这个文件部署到 Cloudflare Workers 后，把生成的 URL 填进网站
 * 「店长设置 → 开播状态代理地址」，即可实现全自动实时开播监测。
 *
 * 部署步骤：
 *   1. 打开 https://dash.cloudflare.com → Workers & Pages → Create Worker
 *   2. 粘贴本文件全部内容并 Deploy
 *   3. 复制得到的 https://xxx.your-subdomain.workers.dev 填入网站设置
 *
 * 免费额度足够个人站点使用。
 */
const MID = '3747582746562151';
const TARGET = `https://api.live.bilibili.com/room/v1/Room/getRoomInfoOld?mid=${MID}`;

export default {
  async fetch(request) {
    const headers = new Headers({
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type',
      'Cache-Control': 'no-store'
    });
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers });
    }
    try {
      const upstream = await fetch(TARGET, {
        headers: {
          'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36',
          'Referer': `https://space.bilibili.com/${MID}`
        }
      });
      const data = await upstream.text();
      return new Response(data, {
        status: 200,
        headers: { ...headers, 'Content-Type': 'application/json; charset=utf-8' }
      });
    } catch (e) {
      return new Response(JSON.stringify({ code: -1, message: String(e) }), {
        status: 502,
        headers: { ...headers, 'Content-Type': 'application/json; charset=utf-8' }
      });
    }
  }
};
