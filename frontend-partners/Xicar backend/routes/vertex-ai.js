/**
 * Vertex AI Routes (merged from Vertex-Xicar-Ai-main)
 * 
 * AI-powered endpoints using Google Vertex AI (Gemini 2.0 Flash + Imagen 3).
 * 
 * Endpoints:
 * - POST /chat            → Conversational AI chat
 * - POST /analyze-image   → Image analysis
 * - POST /enhance-image   → Food photo enhancement (Gemini + Imagen 3)
 * - POST /validate-image  → Food image validation
 * - POST /clear           → Clear chat session
 */

const express = require('express');
const fs = require('fs');
const path = require('path');
const { VertexAI } = require('@google-cloud/vertexai');
const { GoogleAuth } = require('google-auth-library');
const router = express.Router();

// ============ AUTHENTICATION SETUP ============
if (process.env.GOOGLE_CREDENTIALS_JSON && !process.env.GOOGLE_APPLICATION_CREDENTIALS) {
  const credPath = path.join('/tmp', 'gcp-credentials.json');
  fs.writeFileSync(credPath, process.env.GOOGLE_CREDENTIALS_JSON);
  process.env.GOOGLE_APPLICATION_CREDENTIALS = credPath;
  console.log('✅ [AI] GCP credentials written to', credPath);
}

// Initialize Vertex AI
const GCP_PROJECT = process.env.GCP_PROJECT_ID || 'omnisystem-35da9';
const GCP_LOCATION = process.env.GCP_LOCATION || 'us-central1';

const vertexAI = new VertexAI({
  project: GCP_PROJECT,
  location: GCP_LOCATION,
});

const auth = new GoogleAuth({
  scopes: ['https://www.googleapis.com/auth/cloud-platform'],
});

const chatModel = vertexAI.getGenerativeModel({ model: 'gemini-2.0-flash' });
const visionModel = vertexAI.getGenerativeModel({ model: 'gemini-2.0-flash' });

// Helper: parse data URI or return raw base64
function parseImageData(imageInput, fallbackMimeType) {
  let base64Data = imageInput;
  let mimeType = fallbackMimeType || 'image/jpeg';
  if (imageInput.startsWith('data:')) {
    const match = imageInput.match(/^data:(.+?);base64,(.+)$/);
    if (match) {
      mimeType = match[1];
      base64Data = match[2];
    }
  }
  return { base64Data, mimeType };
}

// Store conversation sessions in memory
const sessions = new Map();

// Session cleanup - remove sessions older than 1 hour
setInterval(() => {
  const oneHourAgo = Date.now() - 60 * 60 * 1000;
  for (const [sessionId, session] of sessions) {
    if (session.lastActivity < oneHourAgo) {
      sessions.delete(sessionId);
    }
  }
}, 15 * 60 * 1000);

// ============ CHAT ============
router.post('/chat', async (req, res) => {
  try {
    const { message, sessionId } = req.body;

    if (!message) {
      return res.status(400).json({ error: 'Message is required' });
    }

    const sid = sessionId || `anon_${Date.now()}`;

    let session = sessions.get(sid);
    if (!session) {
      session = {
        chat: chatModel.startChat({
          generationConfig: {
            temperature: 0.7,
            topP: 0.95,
            topK: 40,
            maxOutputTokens: 800,
          },
          safetySettings: [
            { category: 'HARM_CATEGORY_HARASSMENT', threshold: 'BLOCK_MEDIUM_AND_ABOVE' },
            { category: 'HARM_CATEGORY_HATE_SPEECH', threshold: 'BLOCK_MEDIUM_AND_ABOVE' },
          ],
        }),
        lastActivity: Date.now(),
      };
      sessions.set(sid, session);
    }

    session.lastActivity = Date.now();

    const result = await session.chat.sendMessage(message);
    const response = result.response.candidates?.[0]?.content?.parts?.[0]?.text || '';

    res.json({
      response: response.trim(),
      sessionId: sid,
    });
  } catch (error) {
    console.error('❌ [AI] Chat error:', error.message);
    res.status(500).json({
      error: 'Failed to generate response',
      details: error.message,
    });
  }
});

// ============ IMAGE ANALYSIS ============
router.post('/analyze-image', async (req, res) => {
  try {
    const { image, mimeType, prompt, sessionId } = req.body;

    if (!image) {
      return res.status(400).json({ error: 'Image (base64) is required' });
    }

    const imagePrompt = prompt || 'Analyze this image and describe what you see.';
    const { base64Data, mimeType: parsedMimeType } = parseImageData(image, mimeType);

    const request = {
      contents: [{
        role: 'user',
        parts: [
          { text: imagePrompt },
          { inlineData: { mimeType: parsedMimeType, data: base64Data } },
        ],
      }],
      generationConfig: { temperature: 0.7, topP: 0.95, topK: 40, maxOutputTokens: 800 },
      safetySettings: [
        { category: 'HARM_CATEGORY_HARASSMENT', threshold: 'BLOCK_MEDIUM_AND_ABOVE' },
        { category: 'HARM_CATEGORY_HATE_SPEECH', threshold: 'BLOCK_MEDIUM_AND_ABOVE' },
        { category: 'HARM_CATEGORY_SEXUALLY_EXPLICIT', threshold: 'BLOCK_MEDIUM_AND_ABOVE' },
        { category: 'HARM_CATEGORY_DANGEROUS_CONTENT', threshold: 'BLOCK_MEDIUM_AND_ABOVE' },
      ],
    };

    const result = await visionModel.generateContent(request);
    const response = result.response.candidates?.[0]?.content?.parts?.[0]?.text || '';

    res.json({
      response: response.trim(),
      sessionId: sessionId || null,
    });
  } catch (error) {
    console.error('❌ [AI] Image analysis error:', error.message);
    res.status(500).json({
      error: 'Failed to analyze image',
      details: error.message,
    });
  }
});

// ============ IMAGE ENHANCEMENT ============
router.post('/enhance-image', async (req, res) => {
  try {
    const { image, mimeType } = req.body;

    if (!image) {
      return res.status(400).json({ error: 'Image (base64) is required' });
    }

    const { base64Data, mimeType: parsedMimeType } = parseImageData(image, mimeType);

    // Step 1: Analyze food photo with Gemini
    console.log('🔍 [AI] Step 1: Analyzing food photo with Gemini...');
    const analysisResult = await visionModel.generateContent({
      contents: [{
        role: 'user',
        parts: [
          {
            text: 'Describe this food photo in extreme detail for re-creating it. Include: the exact food item/dish name, all visible ingredients, plating style, plate/bowl type and color, garnishes, sauce placement, portion size, background surface/table, any props visible, and the overall color palette. Be very specific and concise (max 3 sentences). Do NOT say "the image shows" — just describe the food directly.',
          },
          { inlineData: { mimeType: parsedMimeType, data: base64Data } },
        ],
      }],
      generationConfig: { temperature: 0.3, maxOutputTokens: 300 },
    });

    const foodDescription = analysisResult.response.candidates?.[0]?.content?.parts?.[0]?.text || '';
    if (!foodDescription) {
      return res.status(500).json({ error: 'Failed to analyze the food photo' });
    }
    console.log('📝 [AI] Food description:', foodDescription.substring(0, 100) + '...');

    // Step 2: Generate enhanced versions with Imagen 3
    console.log('🎨 [AI] Step 2: Generating enhanced versions with Imagen...');
    const client = await auth.getClient();
    const imagenUrl = `https://${GCP_LOCATION}-aiplatform.googleapis.com/v1/projects/${GCP_PROJECT}/locations/${GCP_LOCATION}/publishers/google/models/imagen-3.0-generate-002:predict`;

    const stylePrompts = [
      `Professional food photography, top-down angle, bright natural lighting, clean white background: ${foodDescription}`,
      `Warm golden hour food photography, appetizing and vibrant, shallow depth of field: ${foodDescription}`,
      `Studio food photography with soft even lighting, high-end restaurant style presentation: ${foodDescription}`,
      `Premium food delivery app menu photo, bright and crisp, beautiful plating on clean surface: ${foodDescription}`,
    ];

    const promises = stylePrompts.map(async (prompt) => {
      try {
        const response = await client.request({
          url: imagenUrl,
          method: 'POST',
          data: {
            instances: [{ prompt }],
            parameters: { sampleCount: 1, aspectRatio: '1:1', safetyFilterLevel: 'block_few' },
          },
        });
        return response.data.predictions?.[0]?.bytesBase64Encoded || null;
      } catch (err) {
        console.error('[AI] Generation variant failed:', err.response?.data?.error?.message || err.message);
        return null;
      }
    });

    const results = await Promise.all(promises);
    const images = results.filter(Boolean);

    if (images.length === 0) {
      return res.status(500).json({
        error: 'Failed to generate enhanced images. Make sure Imagen API is enabled in your GCP project.',
      });
    }

    console.log(`✅ [AI] Enhanced image: ${images.length} variants generated`);
    res.json({ images });
  } catch (error) {
    console.error('❌ [AI] Image enhance error:', error.message);
    res.status(500).json({
      error: 'Failed to enhance image',
      details: error.message,
    });
  }
});

// ============ IMAGE VALIDATION ============
router.post('/validate-image', async (req, res) => {
  try {
    const { image, mimeType } = req.body;

    if (!image) {
      return res.status(400).json({ error: 'Image (base64) is required' });
    }

    const { base64Data, mimeType: parsedMimeType } = parseImageData(image, mimeType);

    const result = await visionModel.generateContent({
      contents: [{
        role: 'user',
        parts: [
          {
            text: `You are a strict image validator for a food delivery merchant app. Analyze this image and determine if it is appropriate for a food/beverage menu listing.

ACCEPT if the image shows:
- Food items, dishes, meals, snacks, desserts
- Beverages (coffee, juice, smoothies, etc.)
- Ingredients or raw food items
- Food packaging or food containers with food visible
- Restaurant/cafe menu-appropriate content

REJECT if the image shows:
- People, selfies, faces
- Non-food objects (electronics, furniture, vehicles, etc.)
- Screenshots, memes, text-heavy images
- Blurry/unrecognizable content
- Inappropriate or offensive content
- Empty plates/containers with no food
- Landscapes, buildings, animals (unless the animal IS the food product like raw fish/meat)

Respond with ONLY valid JSON (no markdown, no code blocks):
{"valid": true} or {"valid": false, "reason": "brief reason"}`,
          },
          { inlineData: { mimeType: parsedMimeType, data: base64Data } },
        ],
      }],
      generationConfig: { temperature: 0.1, maxOutputTokens: 100 },
    });

    const rawText = result.response.candidates?.[0]?.content?.parts?.[0]?.text || '';
    const cleaned = rawText.replace(/```json\n?/g, '').replace(/```\n?/g, '').trim();

    try {
      const parsed = JSON.parse(cleaned);
      console.log(`🔍 [AI] Image validation: ${parsed.valid ? '✅ VALID' : '❌ REJECTED'} ${parsed.reason || ''}`);
      res.json({
        valid: parsed.valid === true,
        reason: parsed.reason || null,
      });
    } catch {
      console.warn('⚠️ [AI] Image validation: Could not parse AI response, accepting image. Raw:', rawText);
      res.json({ valid: true, reason: null });
    }
  } catch (error) {
    console.error('❌ [AI] Image validation error:', error.message);
    res.status(500).json({
      error: 'Failed to validate image',
      details: error.message,
    });
  }
});

// ============ CLEAR SESSION ============
router.post('/clear', (req, res) => {
  const { sessionId } = req.body;

  if (sessionId && sessions.has(sessionId)) {
    sessions.delete(sessionId);
    res.json({ success: true, message: 'Session cleared' });
  } else {
    res.json({ success: true, message: 'No session found (already cleared)' });
  }
});

module.exports = router;
