from langchain_core.tools import tool
import requests
import logging

# Setup logging
logging.basicConfig(level=logging.INFO, format='%(asctime)s - %(levelname)s - %(message)s')
logger = logging.getLogger(__name__)

def get_coordinates(location):
    """Get latitude and longitude for a given location using Nominatim API."""
    url = "https://nominatim.openstreetmap.org/search"
    params = {
        "q": location,
        "format": "json",
        "limit": 1
    }
    headers = {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
    }
    
    try:
        response = requests.get(url, params=params, headers=headers)
        response.raise_for_status()
        data = response.json()
        
        if data:
            lat = float(data[0]["lat"])
            lon = float(data[0]["lon"])
            logger.info(f"Found coordinates for {location}: {lat}, {lon}")
            return lat, lon
        else:
            logger.warning(f"No coordinates found for location: {location}")
            return None, None
    except Exception as e:
        logger.error(f"Error getting coordinates for {location}: {e}")
        return None, None

def get_open_meteo_data(lat, lon, past_days=3):
    """Get weather data from Open-Meteo API."""
    url = (
        f"https://api.open-meteo.com/v1/forecast?"
        f"latitude={lat}&longitude={lon}&past_days={past_days}&forecast_days=1"
        f"&hourly=precipitation,soil_moisture_0_to_1cm,temperature_2m,relative_humidity_2m,wind_speed_10m"
        f"&daily=temperature_2m_max,temperature_2m_min,precipitation_sum"
    )
    
    try:
        response = requests.get(url)
        response.raise_for_status()
        data = response.json()
        
        hourly = data.get("hourly", {})
        daily = data.get("daily", {})
        
        # Get hourly data
        precipitation = hourly.get("precipitation", [])
        soil_moisture = hourly.get("soil_moisture_0_to_1cm", [])
        temperature = hourly.get("temperature_2m", [])
        humidity = hourly.get("relative_humidity_2m", [])
        wind_speed = hourly.get("wind_speed_10m", [])
        
        # Get daily data
        temp_max = daily.get("temperature_2m_max", [])
        temp_min = daily.get("temperature_2m_min", [])
        daily_precipitation = daily.get("precipitation_sum", [])
        
        # Calculate averages for non-empty lists
        avg_precipitation = sum(precipitation) / len(precipitation) if precipitation else 0
        avg_soil_moisture = sum(soil_moisture) / len(soil_moisture) if soil_moisture else 0
        avg_temperature = sum(temperature) / len(temperature) if temperature else 0
        avg_humidity = sum(humidity) / len(humidity) if humidity else 0
        avg_wind_speed = sum(wind_speed) / len(wind_speed) if wind_speed else 0
        
        return {
            "avg_precipitation": avg_precipitation,
            "avg_soil_moisture": avg_soil_moisture,
            "avg_temperature": avg_temperature,
            "avg_humidity": avg_humidity,
            "avg_wind_speed": avg_wind_speed,
            "daily_temp_max": temp_max[0] if temp_max else None,
            "daily_temp_min": temp_min[0] if temp_min else None,
            "daily_precipitation": daily_precipitation[0] if daily_precipitation else None
        }
        
    except Exception as e:
        logger.error(f"Error getting weather data: {e}")
        raise Exception(f"Open-Meteo API request failed: {e}")

@tool
def weather_info_tool(location: str) -> str:
    """
    Fetches weather information for a given location using Open-Meteo API. 
    Provides detailed weather data useful for determining rust disease pressure 
    and optimal treatment conditions including precipitation, soil moisture, temperature, and humidity.
    
    Args:
        location (str): The location to get weather information for
        
    Returns:
        str: Comprehensive weather information including temperature, humidity, precipitation, 
             soil moisture, and wind conditions with rust disease risk assessment
    """
    try:
        logger.info(f"Fetching weather for location: {location}")
        
        # Get coordinates for the location
        lat, lon = get_coordinates(location)
        if lat is None or lon is None:
            return f"Unable to find coordinates for location: {location}. Please check if the location name is correct."
        
        # Get weather data from Open-Meteo
        weather_data = get_open_meteo_data(lat, lon)
        
        # Format the weather information
        formatted_weather = f"""
🌤️ WEATHER INFORMATION FOR {location.upper()}

📍 COORDINATES:
   Latitude: {lat:.4f}°
   Longitude: {lon:.4f}°

🌡️ TEMPERATURE:
   Current Average: {weather_data['avg_temperature']:.1f}°C
   Daily Maximum: {weather_data['daily_temp_max']:.1f}°C
   Daily Minimum: {weather_data['daily_temp_min']:.1f}°C

💧 PRECIPITATION & MOISTURE:
   Average Precipitation: {weather_data['avg_precipitation']:.2f} mm/hour
   Daily Precipitation: {weather_data['daily_precipitation']:.1f} mm
   Soil Moisture (0-1cm): {weather_data['avg_soil_moisture']:.3f} m³/m³

💨 ATMOSPHERIC CONDITIONS:
   Relative Humidity: {weather_data['avg_humidity']:.1f}%
   Wind Speed: {weather_data['avg_wind_speed']:.1f} km/h

🦠 WHEAT RUST DISEASE RISK ASSESSMENT:
"""
        
        # Add rust disease risk assessment
        temp = weather_data['avg_temperature']
        humidity = weather_data['avg_humidity']
        precipitation = weather_data['avg_precipitation']
        
        risk_factors = []
        risk_level = "LOW"
        
        # Temperature risk (optimal rust temperature: 15-25°C)
        if 15 <= temp <= 25:
            risk_factors.append("✅ Temperature favorable for rust development (15-25°C)")
            risk_level = "MODERATE"
        elif temp < 10 or temp > 30:
            risk_factors.append("❄️ Temperature unfavorable for rust (too cold/hot)")
        else:
            risk_factors.append("⚠️ Temperature moderately suitable for rust")
            
        # Humidity risk (high humidity favors rust)
        if humidity >= 80:
            risk_factors.append("⚠️ High humidity favorable for rust spore germination (≥80%)")
            risk_level = "HIGH" if risk_level != "LOW" else "MODERATE"
        elif humidity >= 60:
            risk_factors.append("⚠️ Moderate humidity, some rust risk (60-80%)")
            risk_level = "MODERATE" if risk_level == "LOW" else risk_level
        else:
            risk_factors.append("✅ Low humidity unfavorable for rust (<60%)")
            
        # Precipitation risk
        if precipitation > 0.5:
            risk_factors.append("🌧️ Recent precipitation increases rust infection risk")
            risk_level = "HIGH" if risk_level != "LOW" else "MODERATE"
        elif precipitation > 0.1:
            risk_factors.append("🌦️ Light precipitation, moderate rust risk")
            risk_level = "MODERATE" if risk_level == "LOW" else risk_level
        else:
            risk_factors.append("☀️ Dry conditions unfavorable for rust")
            
        # Soil moisture consideration
        if weather_data['avg_soil_moisture'] > 0.3:
            risk_factors.append("💧 High soil moisture may increase disease pressure")
        
        formatted_weather += f"   Risk Level: {risk_level}\n"
        for factor in risk_factors:
            formatted_weather += f"   {factor}\n"
            
        formatted_weather += f"""
📋 RECOMMENDATIONS:
   - Monitor fields closely if risk level is MODERATE or HIGH
   - Consider preventive fungicide application in HIGH risk conditions
   - Check weather forecast for extended periods of favorable conditions
   - Scout fields more frequently during favorable weather periods

ℹ️ Data provided by Open-Meteo API (past 3 days average + today's forecast)
        """
        
        logger.info(f"Successfully retrieved weather data for {location}")
        return formatted_weather.strip()
    
    except Exception as e:
        logger.error(f"Error fetching weather data: {str(e)}")
        
        # Provide fallback response instead of failing completely
        return (f"Unable to fetch weather data for {location}. "
                f"Error: {str(e)}. Please check if the location is valid or try again later.")