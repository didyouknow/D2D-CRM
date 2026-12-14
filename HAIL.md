# Stormey and Saley

Open either project from a full checkout in Xcode 26. Both use the shared HailKit folder and system zlib. No API key, backend or Firebase credentials are required for weather.

- **Stormey/Stormey.xcodeproj** builds the independent iPhone and iPad app. Use the sliders button and Find peak for a quick tour. Pan to read the center cell, or search by address. The minimum filter affects the colored overlay only. Find peak resets it to half an inch.
- **D2D CRM.xcodeproj** builds the CRM. Tap Hail on the map to enable downloads. Tap a pin for the raw estimate at that lead. Existing lead storage in this repository is an in-memory scaffold. Use sample leads only. Keep this checkout separate from any newer production copy.

## Interpreting the map

NOAA MRMS CONUS MESH estimates maximum diameter. Latest is a single scan. The other windows show the maximum in each cell over the preceding hour or 24 hours, potentially from different storms. Times are the product reference time displayed locally. The rolling products do not specify an impact time. Each reading covers a 0.01° cell. It cannot establish property damage. Negative codes are unavailable. Color thresholds in inches are inclusive. Overviews with many hits show a subset of peak cells. Zoom in for unsampled coverage.

The active map checks the latest and hourly feeds every two minutes and the daily product every 30 minutes. Each app caches the last decoded source file for each window in its own purgeable cache. A failed refresh keeps the dated scan visible. The basemap and search may still need connectivity. There is no background alert service, long-term storm archive or human verification. NOAA requests download a national grid without lead details. Address searches use Apple Maps.

[NOAA products](https://mrms.ncep.noaa.gov/2D/) · [GRIB2 table](https://www.nssl.noaa.gov/projects/mrms/operational/tables.php)

## Checks

Run `bash Tests/build-ios.sh` on a Mac with the iOS 26 simulator SDK. For the data regression test install NumPy and eccodes in a Python environment with a C compiler and zlib headers. Run `python Tests/verify.py` to fetch all three feeds or pass three gzip paths in latest, hourly, daily order. It checks full-grid equality against ecCodes, timestamp, filtered indices and rejection of truncated, corrupted and mismatched products. A change to NOAA packing may require a decoder update.

On device, try switching windows during refresh, toggling the layer off, tapping a sample pin, changing opacity, finding the peak, then going offline and refreshing. Confirm the saved scan and its original timestamp remain visible. Verify rolling windows separately.
