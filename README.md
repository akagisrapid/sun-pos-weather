# sun-pos-weather

A browser-based app that shows real-time sun position and weather for any location on Earth.

## Features

- **Sun position** — current altitude and azimuth, with a live compass visualization
- **Sun times** — sunrise, sunset, solar noon, and day length
- **Weather** — temperature, condition, humidity, and wind speed via [Open-Meteo](https://open-meteo.com/) (no API key required)
- **Location** — use the browser's Geolocation API or enter coordinates manually

## Usage

Open `index.html` in a browser (served over HTTP/HTTPS for Geolocation to work), then either click **Use My Location** or enter a latitude/longitude and click **Search**.

## Dependencies

- [SunCalc](https://github.com/mourner/suncalc) — sun position calculations (loaded via CDN)
- [Open-Meteo API](https://open-meteo.com/) — free weather data, no key needed
