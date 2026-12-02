
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json",
    },
  });
}

Deno.serve(async (req: Request) => {
  // Handle browser preflight requests.
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      status: 200,
      headers: corsHeaders,
    });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  try {
    const groqApiKey = Deno.env.get("GROQ_API_KEY");

    if (!groqApiKey) {
      console.error("GROQ_API_KEY secret is missing.");
      return jsonResponse(
        { error: "Chatbot configuration is unavailable." },
        500,
      );
    }

    const body = await req.json();
    const prompt = body.prompt;

    if (typeof prompt !== "string" || !prompt.trim()) {
      return jsonResponse(
        { error: "A valid prompt is required." },
        400,
      );
    }

    const groqResponse = await fetch(
      "https://api.groq.com/openai/v1/chat/completions",
      {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${groqApiKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          model: "openai/gpt-oss-20b",
          messages: [
            {
              role: "user",
              content: prompt,
            },
          ],
          temperature: 0.3,
          max_tokens: 1024,
        }),
      },
    );

    if (!groqResponse.ok) {
      const errorText = await groqResponse.text();

      console.error(
        "Groq API error:",
        groqResponse.status,
        errorText,
      );

      return jsonResponse(
        { error: "The AI service could not generate a response." },
        502,
      );
    }

    const result = await groqResponse.json();
    const reply = result.choices?.[0]?.message?.content;

    if (typeof reply !== "string" || !reply.trim()) {
      console.error("Groq returned an empty response.");
      return jsonResponse(
        { error: "The AI service returned an empty response." },
        502,
      );
    }

    return jsonResponse({ reply });
  } catch (error) {
    console.error("Chatbot function error:", error);

    return jsonResponse(
      { error: "Chatbot service is temporarily unavailable." },
      500,
    );
  }
});
