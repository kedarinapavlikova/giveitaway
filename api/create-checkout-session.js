const Stripe = require('stripe');

const SUPABASE_URL = 'https://rpqyszpzyivypbfykakg.supabase.co';
// Public "anon" key: the same one every browser gets in index.html
const SUPABASE_ANON_KEY = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJwcXlzenB6eWl2eXBiZnlrYWtnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzc2NDA3OTUsImV4cCI6MjA5MzIxNjc5NX0.akRGbFRN1kcjDbpt_IAjYA3dWylTeEwjIu3TU7yGMOQ';

// Ask Supabase who this sign-in token belongs to. Returns null if it is missing, fake, or expired.
async function getUser(req) {
  const token = /^Bearer ([\w.-]+)$/.exec(req.headers.authorization || '')?.[1];
  if (!token) return null;
  const r = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
    headers: { apikey: SUPABASE_ANON_KEY, Authorization: `Bearer ${token}` },
  });
  if (r.status >= 500) throw new Error(`Supabase auth returned ${r.status}`);
  if (!r.ok) return null;
  const user = await r.json();
  return user?.id ? user : null;
}

module.exports = async (req, res) => {
  const ALLOWED_ORIGINS = ['https://giveitawayapp.com', 'https://www.giveitawayapp.com', 'https://giveitaway-rose.vercel.app'];
  const origin = req.headers.origin;
  if (ALLOWED_ORIGINS.includes(origin)) res.setHeader('Access-Control-Allow-Origin', origin);
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const stripe = new Stripe(process.env.STRIPE_SECRET_KEY);

  const PRICE_IDS = {
    neighbour: process.env.STRIPE_PRICE_NEIGHBOUR,
    champion:  process.env.STRIPE_PRICE_CHAMPION,
    founding:  process.env.STRIPE_PRICE_FOUNDING,
  };

  const { tier } = req.body || {};
  const priceId = Object.hasOwn(PRICE_IDS, tier) ? PRICE_IDS[tier] : null;

  if (!priceId) {
    return res.status(400).json({ error: 'Invalid tier selected.' });
  }

  // The user id links the payment to the supporter's profile (used by the stripe-webhook function),
  // so it must come from a verified sign-in, never from the request body.
  let user;
  try {
    user = await getUser(req);
  } catch (err) {
    console.error('Auth check failed:', err.message);
    return res.status(503).json({ error: 'Checkout is having a moment. Please try again.' });
  }
  if (!user) {
    return res.status(401).json({ error: 'Please sign in first.' });
  }
  const SITE = 'https://www.giveitawayapp.com';

  try {
    const session = await stripe.checkout.sessions.create({
      mode: 'subscription',
      payment_method_types: ['card'],
      line_items: [{ price: priceId, quantity: 1 }],
      client_reference_id: user.id,
      customer_email: user.email || undefined,
      metadata: { user_id: user.id, tier },
      subscription_data: { metadata: { user_id: user.id, tier } },
      success_url: `${SITE}/?payment=success&tier=${tier}`,
      cancel_url:  `${SITE}/?payment=cancelled`,
    });

    res.status(200).json({ url: session.url });
  } catch (err) {
    console.error('Stripe error:', err.message);
    res.status(500).json({ error: 'Checkout is having a moment. Please try again.' });
  }
};
