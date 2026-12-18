from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.request import ProxyHandler, build_opener

INVENTORY = "http://inventory.lintendo.test:8091/health"
opener = build_opener(ProxyHandler({}))


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/health":
            self.send_error(404)
            return
        try:
            with opener.open(INVENTORY, timeout=2) as response:
                healthy = response.read().strip() == b"inventory-ok"
        except OSError:
            healthy = False
        self.send_response(200 if healthy else 503)
        self.end_headers()
        self.wfile.write(b"orders-ready\n" if healthy else b"inventory-unavailable\n")


HTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
