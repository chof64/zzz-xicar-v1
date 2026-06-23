/**
 * Google Maps API Routes (merged from googlemap-main backend)
 * 
 * Endpoints:
 * - GET /health           → Health check
 * - GET /places/autocomplete → Places autocomplete
 * - GET /places/details   → Place details
 * - GET /directions       → Shortest route directions
 * - POST /directions/multi-stop → Multi-stop directions
 * - GET /static-maps      → Static map URL generator
 * - POST /static-maps/multi-stop → Multi-stop static maps
 */

const express = require('express');
const axios = require('axios');
const router = express.Router();

const GOOGLE_API_KEY = process.env.GOOGLE_MAPS_API_KEY;
const GOOGLE_STATIC_MAPS_API_KEY = process.env.GOOGLE_STATIC_MAPS_API_KEY;
const PLACES_AUTOCOMPLETE_URL = 'https://maps.googleapis.com/maps/api/place/autocomplete/json';
const PLACE_DETAILS_URL = 'https://maps.googleapis.com/maps/api/place/details/json';
const DIRECTIONS_URL = 'https://maps.googleapis.com/maps/api/directions/json';
const STATIC_MAPS_URL = 'https://maps.googleapis.com/maps/api/staticmap';

// ============ HEALTH CHECK ============
router.get('/health', (req, res) => {
  res.json({
    status: 'healthy',
    service: 'XICAR Google Maps Backend',
    timestamp: new Date().toISOString(),
    uptime: process.uptime(),
    environment: process.env.NODE_ENV,
    apiKeysConfigured: {
      googleMaps: !!process.env.GOOGLE_MAPS_API_KEY,
      staticMaps: !!process.env.GOOGLE_STATIC_MAPS_API_KEY
    }
  });
});

// ============ PLACES AUTOCOMPLETE ============
router.get('/places/autocomplete', async (req, res) => {
  try {
    const { input, lat, lng, radius = 50000, country = 'ph' } = req.query;

    if (!input) {
      return res.status(400).json({
        error: 'Missing required parameter: input'
      });
    }

    const params = {
      input: input,
      key: GOOGLE_API_KEY,
      radius: radius,
      components: `country:${country}`
    };

    if (lat && lng) {
      params.location = `${lat},${lng}`;
    }

    const response = await axios.get(PLACES_AUTOCOMPLETE_URL, { params });

    res.json({
      success: true,
      predictions: response.data.predictions,
      status: response.data.status
    });

  } catch (error) {
    console.error('Places Autocomplete Error:', error.message);
    res.status(500).json({
      error: 'Failed to fetch autocomplete results',
      message: error.response?.data?.error_message || error.message
    });
  }
});

// ============ PLACE DETAILS ============
router.get('/places/details', async (req, res) => {
  try {
    const { place_id, fields = 'geometry,formatted_address,name' } = req.query;

    if (!place_id) {
      return res.status(400).json({
        error: 'Missing required parameter: place_id'
      });
    }

    const params = {
      place_id: place_id,
      key: GOOGLE_API_KEY,
      fields: fields
    };

    const response = await axios.get(PLACE_DETAILS_URL, { params });

    res.json({
      success: true,
      result: response.data.result,
      status: response.data.status
    });

  } catch (error) {
    console.error('Place Details Error:', error.message);
    res.status(500).json({
      error: 'Failed to fetch place details',
      message: error.response?.data?.error_message || error.message
    });
  }
});

// ============ DIRECTIONS HELPERS ============
async function fetchRoutes(origin, destination, waypoints, mode, avoid = null) {
  const params = {
    origin,
    destination,
    key: GOOGLE_API_KEY,
    mode,
    alternatives: 'true'
  };
  
  if (waypoints) params.waypoints = waypoints;
  if (avoid) params.avoid = avoid;
  
  try {
    const response = await axios.get(DIRECTIONS_URL, { params });
    return response.data.routes || [];
  } catch (error) {
    console.error(`Error fetching routes (avoid: ${avoid}):`, error.message);
    return [];
  }
}

function getRouteDistance(route) {
  return route.legs.reduce((sum, leg) => sum + leg.distance.value, 0);
}

function getRouteDuration(route) {
  return route.legs.reduce((sum, leg) => sum + leg.duration.value, 0);
}

function getRouteHash(route) {
  const polyline = route.overview_polyline?.points || '';
  return polyline.substring(0, 100);
}

// ============ DIRECTIONS ============
router.get('/directions', async (req, res) => {
  try {
    const {
      origin,
      destination,
      waypoints,
      mode = 'driving',
      avoid,
      route_preference = 'shortest'
    } = req.query;

    if (!origin || !destination) {
      return res.status(400).json({
        error: 'Missing required parameters: origin and destination'
      });
    }

    console.log(`\n🗺️ [Google Maps] Finding SHORTEST route: ${origin} → ${destination}`);

    const avoidOptions = [
      null, 'highways', 'tolls', 'ferries',
      'highways|tolls', 'highways|ferries', 'tolls|ferries', 'highways|tolls|ferries',
    ];

    const routePromises = avoidOptions.map(avoidOption => 
      fetchRoutes(origin, destination, waypoints, mode, avoidOption)
    );

    const allRouteResults = await Promise.all(routePromises);

    const allRoutes = [];
    const seenHashes = new Set();

    allRouteResults.forEach((routes, index) => {
      const avoidOption = avoidOptions[index] || 'none';
      routes.forEach(route => {
        const hash = getRouteHash(route);
        if (!seenHashes.has(hash)) {
          seenHashes.add(hash);
          route._source = avoidOption;
          route._distance = getRouteDistance(route);
          route._duration = getRouteDuration(route);
          allRoutes.push(route);
        }
      });
    });

    console.log(`📊 Found ${allRoutes.length} unique routes from ${avoidOptions.length} queries`);

    allRoutes.sort((a, b) => a._distance - b._distance);

    allRoutes.forEach((route, index) => {
      const km = (route._distance / 1000).toFixed(2);
      const mins = Math.round(route._duration / 60);
      const marker = index === 0 ? '✅ SELECTED →' : '            ';
      console.log(`${marker} Route ${index + 1}: ${km} km, ${mins} min (avoid: ${route._source})`);
    });

    const cleanRoutes = allRoutes.map(route => {
      const { _source, _distance, _duration, ...cleanRoute } = route;
      return cleanRoute;
    });

    res.json({
      success: true,
      routes: cleanRoutes.slice(0, 3),
      status: 'OK',
      geocoded_waypoints: [],
      route_preference: 'shortest',
      total_alternatives: allRoutes.length,
      shortest_distance_km: allRoutes.length > 0 ? (allRoutes[0]._distance / 1000).toFixed(2) : null
    });

  } catch (error) {
    console.error('Directions Error:', error.message);
    res.status(500).json({
      error: 'Failed to fetch directions',
      message: error.response?.data?.error_message || error.message
    });
  }
});

// ============ MULTI-STOP DIRECTIONS ============
router.post('/directions/multi-stop', async (req, res) => {
  try {
    const { origin, destination, stops = [] } = req.body;

    if (!origin || !destination) {
      return res.status(400).json({
        error: 'Missing required parameters: origin and destination'
      });
    }

    const originStr = `${origin.lat},${origin.lng}`;
    const destStr = `${destination.lat},${destination.lng}`;

    let waypoints = null;
    if (stops && stops.length > 0) {
      waypoints = stops.map(stop => `${stop.lat},${stop.lng}`).join('|');
    }

    console.log(`\n🗺️ [Google Maps] Multi-stop: Finding SHORTEST route`);

    const avoidOptions = [null, 'highways', 'tolls', 'highways|tolls'];

    const routePromises = avoidOptions.map(avoidOption =>
      fetchRoutes(originStr, destStr, waypoints, 'driving', avoidOption)
    );

    const allRouteResults = await Promise.all(routePromises);

    const allRoutes = [];
    const seenHashes = new Set();

    allRouteResults.forEach((routes, index) => {
      routes.forEach(route => {
        const hash = getRouteHash(route);
        if (!seenHashes.has(hash)) {
          seenHashes.add(hash);
          route._distance = getRouteDistance(route);
          allRoutes.push(route);
        }
      });
    });

    allRoutes.sort((a, b) => a._distance - b._distance);

    const cleanRoutes = allRoutes.map(route => {
      const { _source, _distance, _duration, ...cleanRoute } = route;
      return cleanRoute;
    });

    res.json({
      success: true,
      routes: cleanRoutes.slice(0, 3),
      status: 'OK',
      route_preference: 'shortest',
      total_alternatives: allRoutes.length
    });

  } catch (error) {
    console.error('Multi-Stop Directions Error:', error.message);
    res.status(500).json({
      error: 'Failed to fetch multi-stop directions',
      message: error.message
    });
  }
});

// ============ STATIC MAPS ============
router.get('/static-maps', (req, res) => {
  try {
    const {
      pickup_lat, pickup_lng, dest_lat, dest_lng,
      size = '600x300', scale = '2', maptype = 'roadmap',
      pickup_label = 'A', dest_label = 'B'
    } = req.query;

    if (!pickup_lat || !pickup_lng || !dest_lat || !dest_lng) {
      return res.status(400).json({
        error: 'Missing required parameters: pickup_lat, pickup_lng, dest_lat, dest_lng'
      });
    }

    const mapUrl = `${STATIC_MAPS_URL}?` +
      `size=${size}&scale=${scale}&maptype=${maptype}&` +
      `markers=color:green|label:${pickup_label}|${pickup_lat},${pickup_lng}&` +
      `markers=color:red|label:${dest_label}|${dest_lat},${dest_lng}&` +
      `path=color:0x4ade80|weight:4|${pickup_lat},${pickup_lng}|${dest_lat},${dest_lng}&` +
      `key=${GOOGLE_STATIC_MAPS_API_KEY}`;

    const returnType = req.query.return || 'url';
    
    if (returnType === 'redirect') {
      res.redirect(mapUrl);
    } else {
      res.json({
        success: true,
        url: mapUrl,
        parameters: {
          pickup: { lat: pickup_lat, lng: pickup_lng },
          destination: { lat: dest_lat, lng: dest_lng },
          size, scale
        }
      });
    }

  } catch (error) {
    console.error('Static Maps Error:', error.message);
    res.status(500).json({
      error: 'Failed to generate static map URL',
      message: error.message
    });
  }
});

// ============ MULTI-STOP STATIC MAPS ============
router.post('/static-maps/multi-stop', (req, res) => {
  try {
    const {
      pickup, destination, stops = [],
      size = '600x300', scale = '2', maptype = 'roadmap'
    } = req.body;

    if (!pickup || !destination) {
      return res.status(400).json({
        error: 'Missing required parameters: pickup and destination'
      });
    }

    let markers = [
      `markers=color:green|label:A|${pickup.lat},${pickup.lng}`,
      `markers=color:red|label:B|${destination.lat},${destination.lng}`
    ];

    stops.forEach((stop, index) => {
      const label = String.fromCharCode(67 + index);
      markers.push(`markers=color:blue|label:${label}|${stop.lat},${stop.lng}`);
    });

    let pathPoints = [`${pickup.lat},${pickup.lng}`];
    stops.forEach(stop => pathPoints.push(`${stop.lat},${stop.lng}`));
    pathPoints.push(`${destination.lat},${destination.lng}`);
    
    const path = `path=color:0x4ade80|weight:4|${pathPoints.join('|')}`;

    const mapUrl = `${STATIC_MAPS_URL}?` +
      `size=${size}&scale=${scale}&maptype=${maptype}&` +
      `${markers.join('&')}&${path}&key=${GOOGLE_STATIC_MAPS_API_KEY}`;

    res.json({
      success: true,
      url: mapUrl,
      parameters: { pickup, destination, stops, size, scale }
    });

  } catch (error) {
    console.error('Multi-Stop Static Maps Error:', error.message);
    res.status(500).json({
      error: 'Failed to generate multi-stop static map URL',
      message: error.message
    });
  }
});

module.exports = router;
