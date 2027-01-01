-- Personal city-level location shared only with the active partner.
-- Coordinates are deliberately coarse (two decimal places) and are not device GPS traces.
CREATE TABLE IF NOT EXISTS profile_locations (
  user_id TEXT PRIMARY KEY REFERENCES profiles(user_id) ON DELETE CASCADE,
  city TEXT NOT NULL CHECK (length(city) BETWEEN 1 AND 100),
  region TEXT CHECK (region IS NULL OR length(region) <= 100),
  country TEXT NOT NULL CHECK (length(country) BETWEEN 1 AND 100),
  country_code TEXT NOT NULL CHECK (length(country_code) = 2),
  latitude REAL NOT NULL CHECK (latitude BETWEEN -90 AND 90 AND ABS(latitude - ROUND(latitude, 2)) < 0.000001),
  longitude REAL NOT NULL CHECK (longitude BETWEEN -180 AND 180 AND ABS(longitude - ROUND(longitude, 2)) < 0.000001),
  time_zone_id TEXT NOT NULL CHECK (length(time_zone_id) BETWEEN 1 AND 100),
  updated_at TEXT NOT NULL
);
