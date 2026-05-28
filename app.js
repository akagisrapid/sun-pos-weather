const WMO_CODES = {
    0: 'Clear sky',
    1: 'Mainly clear', 2: 'Partly cloudy', 3: 'Overcast',
    45: 'Fog', 48: 'Depositing rime fog',
    51: 'Light drizzle', 53: 'Moderate drizzle', 55: 'Dense drizzle',
    61: 'Slight rain', 63: 'Moderate rain', 65: 'Heavy rain',
    71: 'Slight snow', 73: 'Moderate snow', 75: 'Heavy snow', 77: 'Snow grains',
    80: 'Slight showers', 81: 'Moderate showers', 82: 'Violent showers',
    85: 'Slight snow showers', 86: 'Heavy snow showers',
    95: 'Thunderstorm', 96: 'Thunderstorm w/ hail', 99: 'Thunderstorm w/ heavy hail',
};

function formatTime(date) {
    if (!date || isNaN(date)) return 'N/A';
    return date.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
}

function radToDeg(rad) {
    return rad * 180 / Math.PI;
}

function drawCompass(azimuthRad) {
    const canvas = document.getElementById('compassCanvas');
    const ctx = canvas.getContext('2d');
    const cx = 100, cy = 100, r = 84;

    ctx.clearRect(0, 0, 200, 200);

    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, 2 * Math.PI);
    ctx.strokeStyle = 'rgba(252, 211, 77, 0.3)';
    ctx.lineWidth = 2;
    ctx.stroke();

    ctx.fillStyle = 'rgba(221, 232, 245, 0.7)';
    ctx.font = 'bold 13px sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    [['N', 0], ['E', 90], ['S', 180], ['W', 270]].forEach(([label, deg]) => {
        const a = (deg - 90) * Math.PI / 180;
        ctx.fillText(label, cx + (r - 18) * Math.cos(a), cy + (r - 18) * Math.sin(a));
    });

    const sunAngle = azimuthRad - Math.PI / 2;
    const sx = cx + (r - 28) * Math.cos(sunAngle);
    const sy = cy + (r - 28) * Math.sin(sunAngle);

    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(sx, sy);
    ctx.strokeStyle = 'rgba(252, 211, 77, 0.25)';
    ctx.lineWidth = 1.5;
    ctx.stroke();

    ctx.beginPath();
    ctx.arc(sx, sy, 11, 0, 2 * Math.PI);
    ctx.fillStyle = '#fcd34d';
    ctx.shadowColor = '#fcd34d';
    ctx.shadowBlur = 12;
    ctx.fill();
    ctx.shadowBlur = 0;

    ctx.beginPath();
    ctx.arc(cx, cy, 3.5, 0, 2 * Math.PI);
    ctx.fillStyle = 'rgba(221, 232, 245, 0.4)';
    ctx.fill();
}

function updateSunData(lat, lon) {
    const now = new Date();
    const pos = SunCalc.getPosition(now, lat, lon);
    const times = SunCalc.getTimes(now, lat, lon);

    const altDeg = radToDeg(pos.altitude).toFixed(1);
    // SunCalc azimuth is S=0; convert to N=0 clockwise
    const azDeg = ((radToDeg(pos.azimuth) + 180) % 360).toFixed(1);

    document.getElementById('altitude').textContent = `${altDeg}°`;
    document.getElementById('azimuth').textContent = `${azDeg}°`;
    document.getElementById('sunrise').textContent = formatTime(times.sunrise);
    document.getElementById('sunset').textContent = formatTime(times.sunset);
    document.getElementById('solarNoon').textContent = formatTime(times.solarNoon);

    const dayMs = times.sunset - times.sunrise;
    const dayH = Math.floor(dayMs / 3_600_000);
    const dayM = Math.floor((dayMs % 3_600_000) / 60_000);
    document.getElementById('dayLength').textContent = `${dayH}h ${dayM}m`;

    // Draw compass with azimuth in radians (N=0 clockwise → canvas angle)
    const azRad = (parseFloat(azDeg) * Math.PI) / 180;
    drawCompass(azRad + Math.PI / 2);
}

async function fetchWeather(lat, lon) {
    const params = new URLSearchParams({
        latitude: lat,
        longitude: lon,
        current: 'temperature_2m,weather_code,wind_speed_10m,relative_humidity_2m',
        wind_speed_unit: 'mph',
    });
    const res = await fetch(`https://api.open-meteo.com/v1/forecast?${params}`);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = await res.json();
    const c = data.current;

    document.getElementById('temperature').textContent = `${c.temperature_2m}°C`;
    document.getElementById('condition').textContent = WMO_CODES[c.weather_code] ?? `Code ${c.weather_code}`;
    document.getElementById('humidity').textContent = `${c.relative_humidity_2m}%`;
    document.getElementById('windSpeed').textContent = `${c.wind_speed_10m} mph`;
}

function showError(msg) {
    const el = document.getElementById('error');
    el.textContent = msg;
    el.classList.remove('hidden');
}

function clearMessages() {
    document.getElementById('error').classList.add('hidden');
    document.getElementById('loading').classList.add('hidden');
}

async function loadData(lat, lon) {
    clearMessages();
    document.getElementById('results').classList.add('hidden');
    document.getElementById('loading').classList.remove('hidden');

    try {
        updateSunData(lat, lon);
        await fetchWeather(lat, lon);
        document.getElementById('results').classList.remove('hidden');
    } catch (err) {
        showError(`Failed to load data: ${err.message}`);
    } finally {
        document.getElementById('loading').classList.add('hidden');
    }
}

document.getElementById('getLocation').addEventListener('click', () => {
    if (!navigator.geolocation) {
        showError('Geolocation is not supported by your browser.');
        return;
    }
    navigator.geolocation.getCurrentPosition(
        ({ coords }) => loadData(coords.latitude, coords.longitude),
        () => showError('Unable to retrieve your location. Try entering coordinates manually.')
    );
});

document.getElementById('search').addEventListener('click', () => {
    const lat = parseFloat(document.getElementById('lat').value);
    const lon = parseFloat(document.getElementById('lon').value);
    if (isNaN(lat) || lat < -90 || lat > 90) {
        showError('Latitude must be a number between -90 and 90.');
        return;
    }
    if (isNaN(lon) || lon < -180 || lon > 180) {
        showError('Longitude must be a number between -180 and 180.');
        return;
    }
    loadData(lat, lon);
});
