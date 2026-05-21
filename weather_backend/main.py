import os
import datetime
import asyncio
from contextlib import asynccontextmanager
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from motor.motor_asyncio import AsyncIOMotorClient
import httpx
from groq import Groq
from dotenv import load_dotenv

# Load environment variables
load_dotenv()

MONGODB_URI = os.getenv("MONGODB_URI")
OPENWEATHER_API_KEY = os.getenv("OPENWEATHER_API_KEY")
GROQ_API_KEY = os.getenv("GROQ_API_KEY")

if not all([MONGODB_URI, OPENWEATHER_API_KEY, GROQ_API_KEY]):
    raise RuntimeError("Missing required environment variables in .env file.")

groq_client = Groq(api_key=GROQ_API_KEY)

# --- Lifespan / Setup Indexes ---
@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup
    await db.weather_cache.create_index([("city", 1)], unique=True)
    await db.favorites.create_index([("userId", 1), ("city", 1)], unique=True)
    yield
    # Shutdown
    db_client.close()

app = FastAPI(title="AI Mobile Weather API Gateway", lifespan=lifespan)

# Enable CORS for Flutter web/desktop testing local environments
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Initialize Database and Clients
db_client = AsyncIOMotorClient(MONGODB_URI)
db = db_client["weather_db"]

# --- Pydantic Data Models ---
class FavoriteCityRequest(BaseModel):
    userId: str
    city: str

# --- Helper Functions ---
async def fetch_openweather_data(city: str) -> dict:
    url = f"https://api.openweathermap.org/data/2.5/weather?q={city}&units=metric&appid={OPENWEATHER_API_KEY}"
    async with httpx.AsyncClient() as client:
        response = await client.get(url, timeout=10.0)
        if response.status_code == 404:
            raise HTTPException(status_code=404, detail="City not found on OpenWeatherMap.")
        elif response.status_code != 200:
            raise HTTPException(status_code=502, detail="Failed to retrieve data from weather provider.")
        return response.json()

def generate_groq_ai_insight(weather_data: dict) -> str:
    city_name = weather_data.get("name")
    temp = weather_data["main"]["temp"]
    condition = weather_data["weather"][0]["description"]
    humidity = weather_data["main"]["humidity"]
    wind = weather_data["wind"]["speed"]

    system_prompt = (
        "You are a concise mobile app assistant. Analyze the raw weather metrics provided and output a highly dense, structured markdown summary optimized for a small mobile card layout. "
        "Strictly obey these formatting laws:\n"
        "1. Start directly with the summary. Do NOT include greeting text like 'Sure, here is your report' or conversational filler.\n"
        "2. Use short, bulleted points with bold headers.\n"
        "3. Provide exactly three sections: **Summary**, **Outfit Suggestion**, and **Activity Tip**.\n"
        "4. Keep sentences brief to prevent screen layout overflows."
    )
    
    user_content = f"City: {city_name}, Temp: {temp}°C, Condition: {condition}, Humidity: {humidity}%, Wind Speed: {wind} m/s."

    def _call():
        completion = groq_client.chat.completions.create(
            model="llama-3.1-8b-instant",
            messages=[
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_content}
            ],
            temperature=0.3,
            max_tokens=250
        )
        return completion.choices[0].message.content.strip()

    try:
        return _call()
    except Exception as e:
        print(f"Groq error: {e}")
        return "**Summary**: AI evaluation temporarily unavailable.\n**Outfit Suggestion**: Dress standard for current visibility conditions.\n**Activity Tip**: Plan normally."

# --- API Endpoints ---
@app.get("/api/weather")
async def get_weather(city: str = Query(..., description="Name of the city to lookup")):
    normalized_city = city.strip().lower()
    now = datetime.datetime.now(datetime.timezone.utc)
    
    # 1. Check Cache
    cached_record = await db.weather_cache.find_one({"city": normalized_city})
    if cached_record:
        cache_time = cached_record["timestamp"].replace(tzinfo=datetime.timezone.utc)
        if (now - cache_time) < datetime.timedelta(minutes=30):
            return cached_record["data"]

    # 2. Cache Miss - Fetch New Data
    raw_weather = await fetch_openweather_data(normalized_city)
    ai_insight = generate_groq_ai_insight(raw_weather)
    
    # Build Unified Payload
    unified_response = {
        "cityName": raw_weather.get("name"),
        "country": raw_weather.get("sys", {}).get("country"),
        "temperature": raw_weather["main"]["temp"],
        "feelsLike": raw_weather["main"]["feels_like"],
        "humidity": raw_weather["main"]["humidity"],
        "windSpeed": raw_weather["wind"]["speed"],
        "condition": raw_weather["weather"][0]["main"],
        "description": raw_weather["weather"][0]["description"].title(),
        "iconCode": raw_weather["weather"][0]["icon"],
        "aiInsight": ai_insight
    }
    
    # 3. Update Cache Upsert
    await db.weather_cache.update_one(
        {"city": normalized_city},
        {"$set": {"timestamp": now, "data": unified_response}},
        upsert=True
    )
    
    return unified_response

@app.get("/api/favorites/{user_id}")
async def get_favorites(user_id: str):
    cursor = db.favorites.find({"userId": user_id})
    favorites = await cursor.to_list(length=100)
    return [fav["city"] for fav in favorites]

@app.post("/api/favorites")
async def add_favorite(request: FavoriteCityRequest):
    try:
        await db.favorites.insert_one({
            "userId": request.userId,
            "city": request.city.strip().lower()
        })
        return {"status": "success", "message": f"{request.city} added to favorites."}
    except Exception:
        raise HTTPException(status_code=400, detail="City already in favorites or invalid input data.")

@app.delete("/api/favorites")
async def remove_favorite(request: FavoriteCityRequest):
    result = await db.favorites.delete_one({
        "userId": request.userId,
        "city": request.city.strip().lower()
    })
    if result.deleted_count == 0:
        raise HTTPException(status_code=404, detail="Favorite city entry not found.")
    return {"status": "success", "message": f"{request.city} removed from favorites."}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)