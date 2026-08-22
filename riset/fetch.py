import sys, re, io
import requests

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')

UA = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'}

def strip_html(html):
    html = re.sub(r'(?is)<(script|style|noscript)[^>]*>.*?</\1>', ' ', html)
    html = re.sub(r'(?s)<[^>]+>', ' ', html)
    html = re.sub(r'&nbsp;|&#160;', ' ', html)
    html = re.sub(r'&amp;', '&', html)
    html = re.sub(r'&quot;', '"', html)
    html = re.sub(r'&#39;|&apos;', "'", html)
    html = re.sub(r'&lt;', '<', html)
    html = re.sub(r'&gt;', '>', html)
    html = re.sub(r'[ \t]+', ' ', html)
    html = re.sub(r'\n\s*\n+', '\n', html)
    return html.strip()

def fetch(url, maxlen=4000, timeout=25):
    try:
        r = requests.get(url, headers=UA, timeout=timeout, allow_redirects=True)
        txt = strip_html(r.text)
        print(f"===== URL: {url} [status {r.status_code}] =====")
        print(txt[:maxlen])
        print("... [TRUNCATED]" if len(txt) > maxlen else "")
        print()
    except Exception as e:
        print(f"===== URL: {url} [ERROR] {e} =====")

if __name__ == '__main__':
    for u in sys.argv[1:]:
        fetch(u)
