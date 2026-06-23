/**
 * OSM/OSRM Routes (merged from OSM-BACKEND-main)
 * 
 * Free routing using OpenStreetMap data via OSRM.
 * 
 * Endpoints:
 * - GET /health            → Health check
 * - GET /directions        → Driving directions (OSRM)
 * - GET /distance-matrix   → Distance matrix
 * - GET /geocode           → Forward/reverse geocoding (Nominatim)
 * - POST /calculate-fare   → Fare calculation
 */

const express = require('express');
const fetch = require('node-fetch');
const router = express.Router();

// Comma-separated list of OSRM mirrors to try in order.
// router.project-osrm.org is a free demo server — unreliable & rate-limited,
// so we try other mirrors first and keep it only as a last resort.
const OSRM_SERVERS = (process.env.OSRM_SERVERS ||
  process.env.OSRM_SERVER ||
  'https://routing.openstreetmap.de/routed-car,https://router.project-osrm.org'
).split(',').map(s => s.trim()).filter(Boolean);

// Kept for backwards-compat (health endpoint, logs).
const OSRM_SERVER = OSRM_SERVERS[0];

const GOOGLE_MAPS_API_KEY = process.env.GOOGLE_MAPS_API_KEY || '';

// Robust JSON fetch with timeout, content-type check, and limited retries.
async function fetchJsonSafe(url, { timeoutMs = 8000, retries = 1, headers } = {}) {
  let lastErr;
  for (let attempt = 0; attempt <= retries; attempt++) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetch(url, { signal: controller.signal, headers });
      clearTimeout(timer);
      const ct = (res.headers.get('content-type') || '').toLowerCase();
      if (!res.ok) {
        const body = await res.text().catch(() => '');
        throw new Error(`HTTP ${res.status} ${res.statusText} — ${body.slice(0, 120)}`);
      }
      if (!ct.includes('json')) {
        const body = await res.text().catch(() => '');
        throw new Error(`Non-JSON response (content-type=${ct || 'unknown'}): ${body.slice(0, 120)}`);
      }
      return await res.json();
    } catch (err) {
      clearTimeout(timer);
      lastErr = err;
      // exponential backoff before next retry: 250ms, 500ms, ...
      if (attempt < retries) {
        await new Promise(r => setTimeout(r, 250 * Math.pow(2, attempt)));
      }
    }
  }
  throw lastErr;
}

// Try each OSRM mirror in order; return first successful "Ok" payload.
async function fetchOsrmRoute(pathAndQuery) {
  const errors = [];
  for (const base of OSRM_SERVERS) {
    const url = `${base}${pathAndQuery}`;
    try {
      const data = await fetchJsonSafe(url, { timeoutMs: 8000, retries: 1 });
      if (data && data.code === 'Ok') return { data, server: base };
      errors.push(`${base}: ${data && data.message ? data.message : data && data.code}`);
    } catch (err) {
      errors.push(`${base}: ${err.message}`);
    }
  }
  const e = new Error(`All OSRM servers failed: ${errors.join(' | ')}`);
  e.osrmErrors = errors;
  throw e;
}

// Haversine distance (meters) between two lat/lng pairs.
function haversineMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = d => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}

// Encode a 2-point polyline (Google polyline algorithm) as a fallback geometry
// for degenerate / no-route cases.
function encodePolyline(points) {
  let result = '';
  let prevLat = 0;
  let prevLng = 0;
  for (const [lat, lng] of points) {
    const iLat = Math.round(lat * 1e5);
    const iLng = Math.round(lng * 1e5);
    const dLat = iLat - prevLat;
    const dLng = iLng - prevLng;
    prevLat = iLat;
    prevLng = iLng;
    for (let v of [dLat, dLng]) {
      v = v < 0 ? ~(v << 1) : v << 1;
      while (v >= 0x20) {
        result += String.fromCharCode((0x20 | (v & 0x1f)) + 63);
        v >>= 5;
      }
      result += String.fromCharCode(v + 63);
    }
  }
  return result;
}

// Google Directions fallback (used when all OSRM mirrors fail).
async function fetchGoogleDirections(originLat, originLng, destLat, destLng, alternatives) {
  if (!GOOGLE_MAPS_API_KEY) {
    throw new Error('Google Directions fallback unavailable (no GOOGLE_MAPS_API_KEY)');
  }
  const url =
    `https://maps.googleapis.com/maps/api/directions/json` +
    `?origin=${originLat},${originLng}` +
    `&destination=${destLat},${destLng}` +
    `&mode=driving` +
    `&alternatives=${alternatives ? 'true' : 'false'}` +
    `&key=${GOOGLE_MAPS_API_KEY}`;
  const data = await fetchJsonSafe(url, { timeoutMs: 8000, retries: 1 });
  if (data.status !== 'OK') {
    throw new Error(`Google Directions: ${data.status} ${data.error_message || ''}`.trim());
  }
  return data;
}

// ============ HELPERS ============
function formatDistance(meters) {
  if (meters < 1000) {
    return `${Math.round(meters)} m`;
  }
  return `${(meters / 1000).toFixed(2)} km`;
}

function formatDuration(seconds) {
  if (seconds < 60) {
    return `${Math.round(seconds)} sec`;
  }
  const mins = Math.round(seconds / 60);
  if (mins < 60) {
    return `${mins} min${mins > 1 ? 's' : ''}`;
  }
  const hours = Math.floor(mins / 60);
  const remainingMins = mins % 60;
  return `${hours} hr${hours > 1 ? 's' : ''} ${remainingMins} min`;
}

// ============ HEALTH CHECK ============
router.get('/health', (req, res) => {
  res.json({
    status: 'ok',
    service: 'XICAR Maps Backend (OSM/OSRM)',
    version: '1.0.0',
    osrmServer: OSRM_SERVER
  });
});

// ============ DIRECTIONS ============
router.get('/directions', async (req, res) => {
  try {
    const { origin, destination, alternatives } = req.query;

    if (!origin || !destination) {
      return res.status(400).json({
        success: false,
        error: 'Missing required parameters: origin and destination'
      });
    }

    const [originLat, originLng] = origin.split(',').map(Number);
    const [destLat, destLng] = destination.split(',').map(Number);

    if (isNaN(originLat) || isNaN(originLng) || isNaN(destLat) || isNaN(destLng)) {
      return res.status(400).json({
        success: false,
        error: 'Invalid coordinates format. Use: lat,lng'
      });
    }

    const wantAlternatives = alternatives === 'true';

    // ---- Degenerate route: origin ≈ destination (e.g. < 5 m apart).
    // OSRM sometimes 500s on these; just return a synthetic zero-route so
    // callers don't crash.
    const straightLineMeters = haversineMeters(originLat, originLng, destLat, destLng);
    if (straightLineMeters < 5) {
      const zeroRoute = {
        summary: 'Route 1',
        legs: [{
          distance: { value: 0, text: formatDistance(0) },
          duration: { value: 0, text: formatDuration(0) },
          start_location: { lat: originLat, lng: originLng },
          end_location: { lat: destLat, lng: destLng },
          steps: []
        }],
        overview_polyline: {
          points: encodePolyline([[originLat, originLng], [destLat, destLng]])
        },
        osrm_raw: { distance: 0, duration: 0, weight: 0 }
      };
      return res.json({
        success: true,
        provider: 'XICAR Maps (degenerate)',
        routes: [zeroRoute],
        osrm: {
          distance: 0,
          duration: 0,
          distanceText: zeroRoute.legs[0].distance.text,
          durationText: zeroRoute.legs[0].duration.text
        }
      });
    }

    const osrmPath = `/route/v1/driving/${originLng},${originLat};${destLng},${destLat}` +
      `?overview=full&geometries=polyline&steps=true&alternatives=${wantAlternatives ? 'true' : 'false'}`;

    let osrmData;
    let usedServer;
    let osrmFailureReason = null;

    try {
      const result = await fetchOsrmRoute(osrmPath);
      osrmData = result.data;
      usedServer = result.server;
      console.log('[OSM] OSRM ok via', usedServer);
    } catch (osrmErr) {
      osrmFailureReason = osrmErr.message;
      console.warn('[OSM] OSRM unavailable, attempting Google fallback:', osrmErr.message);
    }

    // ---- Google Directions fallback ----
    if (!osrmData) {
      try {
        const g = await fetchGoogleDirections(originLat, originLng, destLat, destLng, wantAlternatives);
        const routes = g.routes.map((r, index) => {
          const leg = r.legs[0];
          return {
            summary: r.summary || `Route ${index + 1}`,
            legs: [{
              distance: { value: leg.distance.value, text: leg.distance.text },
              duration: { value: leg.duration.value, text: leg.duration.text },
              start_location: { lat: leg.start_location.lat, lng: leg.start_location.lng },
              end_location: { lat: leg.end_location.lat, lng: leg.end_location.lng },
              steps: (leg.steps || []).map(s => ({
                distance: { value: s.distance.value, text: s.distance.text },
                duration: { value: s.duration.value, text: s.duration.text },
                instruction: (s.html_instructions || '').replace(/<[^>]+>/g, ''),
                maneuver: s.maneuver || ''
              }))
            }],
            overview_polyline: { points: r.overview_polyline?.points || '' },
            osrm_raw: { distance: leg.distance.value, duration: leg.duration.value, weight: 0 }
          };
        });
        routes.sort((a, b) => a.legs[0].distance.value - b.legs[0].distance.value);
        return res.json({
          success: true,
          provider: 'XICAR Maps (Google fallback)',
          routes,
          osrm: {
            distance: routes[0]?.osrm_raw?.distance || 0,
            duration: routes[0]?.osrm_raw?.duration || 0,
            distanceText: routes[0]?.legs[0]?.distance?.text || '',
            durationText: routes[0]?.legs[0]?.duration?.text || ''
          },
          fallback: { reason: osrmFailureReason }
        });
      } catch (gErr) {
        console.error('[OSM] Google fallback also failed:', gErr.message);
        return res.status(502).json({
          success: false,
          error: 'Routing unavailable',
          osrmError: osrmFailureReason,
          fallbackError: gErr.message
        });
      }
    }

    const routes = osrmData.routes.map((route, index) => ({
      summary: `Route ${index + 1}`,
      legs: [{
        distance: { value: Math.round(route.distance), text: formatDistance(route.distance) },
        duration: { value: Math.round(route.duration), text: formatDuration(route.duration) },
        start_location: { lat: originLat, lng: originLng },
        end_location: { lat: destLat, lng: destLng },
        steps: route.legs[0]?.steps?.map(step => ({
          distance: { value: Math.round(step.distance), text: formatDistance(step.distance) },
          duration: { value: Math.round(step.duration), text: formatDuration(step.duration) },
          instruction: step.maneuver?.instruction || '',
          maneuver: step.maneuver?.type || ''
        })) || []
      }],
      overview_polyline: { points: route.geometry },
      osrm_raw: { distance: route.distance, duration: route.duration, weight: route.weight }
    }));

    routes.sort((a, b) => a.legs[0].distance.value - b.legs[0].distance.value);

    const distanceKm = routes[0]?.osrm_raw?.distance / 1000 || 0;
    const durationMins = routes[0]?.osrm_raw?.duration / 60 || 0;

    console.log(`[OSM] Route: ${distanceKm.toFixed(2)} km, ${Math.round(durationMins)} mins`);

    res.json({
      success: true,
      provider: `XICAR Maps (OSRM via ${usedServer})`,
      routes: routes,
      osrm: {
        distance: routes[0]?.osrm_raw?.distance || 0,
        duration: routes[0]?.osrm_raw?.duration || 0,
        distanceText: routes[0]?.legs[0]?.distance?.text || '',
        durationText: routes[0]?.legs[0]?.duration?.text || ''
      }
    });

  } catch (error) {
    console.error('[OSM] Directions error:', error);
    res.status(500).json({ success: false, error: error.message });
  }
});

// ============ DISTANCE MATRIX ============
router.get('/distance-matrix', async (req, res) => {
  try {
    const { origins, destinations } = req.query;

    if (!origins || !destinations) {
      return res.status(400).json({
        success: false,
        error: 'Missing required parameters: origins and destinations'
      });
    }

    const originsList = origins.split('|').map(coord => {
      const [lat, lng] = coord.split(',').map(Number);
      return { lat, lng };
    });

    const destsList = destinations.split('|').map(coord => {
      const [lat, lng] = coord.split(',').map(Number);
      return { lat, lng };
    });

    const allCoords = [...originsList, ...destsList];
    const coordString = allCoords.map(c => `${c.lng},${c.lat}`).join(';');

    const sourceIndices = originsList.map((_, i) => i).join(';');
    const destIndices = destsList.map((_, i) => originsList.length + i).join(';');

    const osrmPath = `/table/v1/driving/${coordString}?sources=${sourceIndices}&destinations=${destIndices}&annotations=distance,duration`;

    console.log('[OSM] Fetching OSRM table:', osrmPath);

    let osrmData;
    let lastErr;
    for (const base of OSRM_SERVERS) {
      try {
        osrmData = await fetchJsonSafe(`${base}${osrmPath}`, { timeoutMs: 8000, retries: 1 });
        if (osrmData && osrmData.code === 'Ok') break;
        lastErr = new Error(osrmData?.message || osrmData?.code || 'OSRM table failed');
        osrmData = null;
      } catch (err) {
        lastErr = err;
        osrmData = null;
      }
    }

    if (!osrmData) {
      return res.status(502).json({
        success: false,
        error: lastErr ? lastErr.message : 'OSRM table request failed'
      });
    }

    const rows = osrmData.durations.map((durationRow, originIndex) => ({
      elements: durationRow.map((duration, destIndex) => {
        const distance = osrmData.distances[originIndex][destIndex];
        return {
          distance: { value: Math.round(distance), text: formatDistance(distance) },
          duration: { value: Math.round(duration), text: formatDuration(duration) },
          status: distance !== null ? 'OK' : 'ZERO_RESULTS'
        };
      })
    }));

    res.json({
      success: true,
      provider: 'XICAR Maps (OSRM)',
      rows: rows,
      origin_addresses: originsList.map(c => `${c.lat},${c.lng}`),
      destination_addresses: destsList.map(c => `${c.lat},${c.lng}`)
    });

  } catch (error) {
    console.error('[OSM] Distance matrix error:', error);
    res.status(500).json({ success: false, error: error.message });
  }
});

// ============ GEOCODE ============
router.get('/geocode', async (req, res) => {
  try {
    const { address, latlng } = req.query;

    let nominatimUrl;

    if (latlng) {
      const [lat, lng] = latlng.split(',').map(Number);
      nominatimUrl = `https://nominatim.openstreetmap.org/reverse?lat=${lat}&lon=${lng}&format=json`;
    } else if (address) {
      nominatimUrl = `https://nominatim.openstreetmap.org/search?q=${encodeURIComponent(address)}&format=json&limit=5`;
    } else {
      return res.status(400).json({
        success: false,
        error: 'Missing required parameter: address or latlng'
      });
    }

    const response = await fetch(nominatimUrl, {
      headers: { 'User-Agent': 'XICAR-Maps/1.0' }
    });
    const data = await response.json();

    let results;

    if (latlng) {
      results = data ? [{
        formatted_address: data.display_name,
        geometry: { location: { lat: parseFloat(data.lat), lng: parseFloat(data.lon) } },
        address_components: data.address
      }] : [];
    } else {
      results = (Array.isArray(data) ? data : []).map(item => ({
        formatted_address: item.display_name,
        geometry: { location: { lat: parseFloat(item.lat), lng: parseFloat(item.lon) } },
        place_id: item.place_id,
        osm_type: item.osm_type,
        osm_id: item.osm_id
      }));
    }

    res.json({
      success: true,
      provider: 'XICAR Maps (Nominatim)',
      results: results
    });

  } catch (error) {
    console.error('[OSM] Geocode error:', error);
    res.status(500).json({ success: false, error: error.message });
  }
});

// ============ CALCULATE FARE ============
router.post('/calculate-fare', (req, res) => {
  try {
    const { distance, duration, fareSettings } = req.body;

    const settings = {
      baseFare: fareSettings?.baseFare || 50,
      perKm: fareSettings?.perKm || 13.5,
      perMin: fareSettings?.perMin || 2,
      bookingFee: fareSettings?.bookingFee || 10
    };

    const km = distance / 1000;
    const mins = duration / 60;

    const distanceFee = km * settings.perKm;
    const timeFee = mins * settings.perMin;
    const total = settings.baseFare + settings.bookingFee + distanceFee + timeFee;

    console.log(`[OSM] Fare calculation: ₱${total.toFixed(2)} (${km.toFixed(2)} km, ${Math.round(mins)} min)`);

    res.json({
      success: true,
      fare: {
        baseFare: settings.baseFare,
        bookingFee: settings.bookingFee,
        distanceFee: Math.round(distanceFee * 100) / 100,
        timeFee: Math.round(timeFee * 100) / 100,
        total: Math.round(total * 100) / 100,
        currency: 'PHP'
      },
      breakdown: {
        distance: { value: distance, km: Math.round(km * 100) / 100, text: formatDistance(distance) },
        duration: { value: duration, mins: Math.round(mins), text: formatDuration(duration) }
      }
    });

  } catch (error) {
    console.error('[OSM] Calculate fare error:', error);
    res.status(500).json({ success: false, error: error.message });
  }
});

module.exports = router;
