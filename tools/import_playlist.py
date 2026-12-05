#!/usr/bin/env python3
"""Import audio you own or have permission to download, without SoundCloud login."""
import argparse
import pathlib
import shutil
import subprocess
import sys
from urllib.parse import urlsplit


def soundcloud_url(value):
    parsed = urlsplit(value)
    if parsed.scheme != 'https' or parsed.hostname not in {'soundcloud.com', 'www.soundcloud.com', 'm.soundcloud.com', 'on.soundcloud.com'} or parsed.username or parsed.password or parsed.port not in (None, 443):
        raise argparse.ArgumentTypeError('Use an HTTPS SoundCloud link.')
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('url', type=soundcloud_url)
    parser.add_argument('--folder', type=pathlib.Path, default=pathlib.Path.home() / 'Music' / 'EMBER Playlist')
    parser.add_argument('--authorized', action='store_true', help='Confirm you own the audio or have permission to download it.')
    args = parser.parse_args()
    if not args.authorized:
        parser.error('Use --authorized only for tracks you own or have permission to download.')
    yt = shutil.which('yt-dlp')
    if not yt or not shutil.which('ffmpeg'):
        parser.error('Install yt-dlp and ffmpeg first (see README).')
    folder = args.folder.expanduser().resolve()
    folder.mkdir(parents=True, exist_ok=True)
    command = [yt, '--ignore-config', '--yes-playlist', '--ignore-errors', '--no-overwrites', '--no-progress', '--restrict-filenames', '--format', 'bestaudio/best', '--extract-audio', '--audio-format', 'm4a', '--embed-metadata', '--paths', str(folder), '--output', '%(playlist_index|0)04d - %(title).100s [%(id)s].%(ext)s', '--', args.url]
    result = subprocess.run(command, check=False)
    files = list(folder.glob('*.m4a'))
    print(f'Audio files in {folder}: {len(files)}. Transfer the folder to Files on iPhone and import it in EMBER.')
    if result.returncode or not files:
        print('Some or all tracks could not be downloaded. No login or access-control workaround is attempted.', file=sys.stderr)
        return result.returncode or 1
    return 0

if __name__ == '__main__':
    sys.exit(main())
