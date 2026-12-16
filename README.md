# YouTube Search

Search YouTube directly from the Noctalia launcher and open a selected video in
your default browser or other `xdg-open` handler.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="screenshot-light.png">
  <img src="screenshot.png" width="560" alt="YouTube results with widescreen thumbnails, channels and durations">
</picture>

[Dark theme](screenshot.png) · [Light theme](screenshot-light.png) · [Watch a video search](demo.gif)

## Plugin

| Field | Value |
| --- | --- |
| ID | `notfinaldev/youtube-search` |
| Entries | Launcher provider: `youtube` |
| Launcher Prefix | `/yt` |

## Requirements

- Install `yt-dlp` on `PATH` for inline results. Without it, you can still
  search YouTube in your browser.
- `xdg-open` opens links in the default browser or registered URL handler.
  If unavailable, the plugin uses `gio open`. With neither installed, select
  the recovery row to copy a search link instead.

## Usage

1. Open the Noctalia launcher and type `/yt`.
2. Press Enter to try **ambient coding**, or type your own query after `/yt `.
3. Select a video to open it. If the search fails, times out, or returns no
   matches, press Enter to search for the same terms on YouTube in your browser.

The launcher shows up to five videos. Each title has a single line of details
with the channel, duration, compact view count and approximate age when available.
Thumbnails appear as they arrive. A loading indicator appears only if the
search is still running after 150 ms.

## Notes

### Network and filesystem effects

- The launcher waits 180 ms after typing before dispatching subsequent searches.
  `yt-dlp` sends the query to YouTube and retrieves metadata, not video files.
  Selecting a browser fallback opens `https://www.youtube.com/results?search_query=...`
  with the query URL-encoded.
- For each displayed video whose thumbnail is not already cached, the plugin
  downloads the 16:9 image at `https://i.ytimg.com/vi/<video-id>/mqdefault.jpg`.
- Thumbnails are stored below the plugin directory at
  `cache/youtube/<video-id>.mq.jpg`. The plugin creates `cache/youtube` when it
  first needs to cache a thumbnail. Cached thumbnails are reused by later
  searches and are not automatically removed.

### Processes and playback

- Searches run the equivalent of
  `yt-dlp --ignore-config --no-warnings --flat-playlist --dump-single-json
  --extractor-args youtubetab:approximate_date 'ytsearch5:<query>'`
  asynchronously with a 15-second timeout. The query is shell-quoted.
  A concurrent `sleep 0.15` delays only the indicator, not the results.
- Activating a video opens `https://www.youtube.com/watch?v=<video-id>&autoplay=1`.
  Whether playback starts automatically depends on the URL handler's autoplay policy.
