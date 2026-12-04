const headers = {
  'content-type': 'text/plain; charset=utf-8',
  'cache-control': 'no-store',
  'referrer-policy': 'no-referrer',
  'x-content-type-options': 'nosniff',
};

export function createHandler({ readDownload }) {
  return async (request) => {
    const head = request.method === 'HEAD';
    if (!head && request.method !== 'GET') {
      return new Response('Method not allowed', {
        status: 405,
        headers: { ...headers, allow: 'GET, HEAD' },
      });
    }

    const url = new URL(request.url);
    const codes = url.searchParams.getAll('code');
    if (codes.length !== 1 || !/^[A-Za-z]{4}[0-9]{3}$/.test(codes[0])) {
      return new Response(head ? null : 'Invalid referral link', {
        status: 400,
        headers,
      });
    }
    const code = codes[0].toUpperCase();

    let download;
    try {
      const candidate = await readDownload();
      if (typeof candidate === 'string' && candidate.length <= 2048 && !/[\s\\]/.test(candidate)) {
        download = new URL(candidate);
      }
    } catch (_) {
      // Keep the code usable if the release configuration is unavailable.
    }

    if (download?.protocol === 'https:' && !download.username && !download.password &&
        !/(^|\/)referral-landing\/?$/.test(download.pathname)) {
      // The default Supabase domain rewrites HTML to plain text. A redirect
      // works on that domain and keeps already-shared invitation URLs valid.
      return new Response(null, {
        status: 302,
        headers: { ...headers, location: download.href },
      });
    }

    return new Response(head ? null : [
      'Freelan Space invitation',
      `Referral code: ${code}`,
      'The app download is currently unavailable. If you already have the app,',
      'sign in and open Profile → Referral program → Enter a referral code.',
    ].join('\n'), { status: 503, headers });
  };
}
