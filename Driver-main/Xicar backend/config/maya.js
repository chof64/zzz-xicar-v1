const DEFAULT_SANDBOX_PUBLIC =
  'pk-Z0OSzLvIcOI2UIvDhdTGVVfRSSeiGStnceqwUE7n0Ah';
const DEFAULT_SANDBOX_SECRET =
  'sk-X8qolYjy62kIzEbr0QRK1h4b4KDVHaNcwMYk39jInSl';

const requestedEnv = (process.env.MAYA_ENV || 'production').toLowerCase();
const isNodeProduction = process.env.NODE_ENV === 'production';
const forceSandbox = process.env.MAYA_FORCE_SANDBOX === 'true';
const env = isNodeProduction && !forceSandbox ? 'production' : requestedEnv;
const isSandbox = env === 'sandbox';
const configuredBaseUrl = process.env.MAYA_BASE_URL || '';

const baseUrl = isSandbox
  ? (process.env.MAYA_SANDBOX_BASE_URL || 'https://pg-sandbox.paymaya.com')
  : (
      process.env.MAYA_PRODUCTION_BASE_URL ||
      (configuredBaseUrl.includes('sandbox') ? '' : configuredBaseUrl) ||
      'https://pg.maya.ph'
    );

const publicKey = isSandbox
  ? (process.env.MAYA_SANDBOX_PUBLIC_KEY || DEFAULT_SANDBOX_PUBLIC)
  : (
      process.env.MAYA_PRODUCTION_PUBLIC_KEY ||
      process.env.MAYA_CHECKOUT_PUBLIC_KEY ||
      process.env.MAYA_PUBLIC_KEY
    );

const secretKey = isSandbox
  ? (process.env.MAYA_SANDBOX_SECRET_KEY || DEFAULT_SANDBOX_SECRET)
  : (
      process.env.MAYA_PRODUCTION_SECRET_KEY ||
      process.env.MAYA_CHECKOUT_SECRET_KEY ||
      process.env.MAYA_SECRET_KEY
    );

function basicAuth(key) {
  return 'Basic ' + Buffer.from(`${key}:`).toString('base64');
}

function safeLogKey(key) {
  if (!key) return 'missing';
  return `${key.slice(0, 8)}...`;
}

module.exports = {
  env,
  isSandbox,
  baseUrl,
  publicKey,
  secretKey,
  basicAuth,
  safeLogKey,
};
