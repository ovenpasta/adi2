# Adi Browser

![adi_browser](screenshot.png)

A small web browser for reading: Adi's [HTML view](../../docs/html_view_spec.md)
showing pages fetched over [AHT](https://github.com/ovenpasta/aht). It shows
what the HTML view can do and is where real pages test it.

## What it is

- **A reader for http and https pages**, with their stylesheets and their
  PNG, JPEG, GIF and SVG images. Documentation, articles, encyclopedia pages
  and search results are what it is for. JSON, XML, logs and other text
  files show as they are, in monospace.
- **CSS laid out as the standards say**: block and inline flow, floats,
  positioning, flex, grid, tables, media queries, custom properties,
  right-to-left text, and old pages in quirks mode.
- **An address bar that also searches**, back and forward to where
  you were on the page, reload that keeps the place and turns into stop, text
  selection and copy, links, also to a place in a page.
- **An example of using the widget**: fetching, the history and what may be
  loaded are the browser's code; the HTML view only asks for what a page
  names.

JavaScript is not currently supported.

What the view reads of HTML and CSS is in
[its specification](../../docs/html_view_spec.md).

## Build and run

It needs [Alire](https://alire.ada.dev) and Python 3, and what the library
needs ([`docs/build.md`](../../docs/build.md)).

```bash
cd extras/browser
./gen.sh          # Ada from the XML, the CSS and the certificates
alr build
./bin/adi_browser                       # the start page
./bin/adi_browser https://example.com/  # an address, or words to search for
./bin/browser_tests
```

## Using it

- **The address bar** takes an address, or words to search for. A name with a
  known ending (`example.com`) is an address and gets `https://`; a single
  word is a search. Start with `?` to search for anything. Enter or Go opens it.
- **A name that does not resolve** offers a search for it. It is not searched
  for by itself, so a mistyped address is not sent to the search engine.
- **Ctrl+F** finds in the page as you type, whatever the case: Enter goes to
  the next match, Shift+Enter to the previous, Escape closes the bar.
- **Right click** on the page for a menu: open a link or copy its address, copy
  the selection, back, forward, reload or stop, select all. Escape closes it.
- **The status line** says what is loading, what failed or was blocked, and
  whether the page came over a secure connection.

## Settings

Kept with [`Adi.Settings`](../../docs/settings.md) (Org `Adi`, App `Browser`),
which also says where the file is. The browser writes the defaults at its
first start and only reads them after.

| Key | Default | Meaning |
|-----|---------|---------|
| `search.engine` | DuckDuckGo's HTML results | the search address, `%s` where the query goes |
| `tls.ca_path` | empty | a PEM file, or a directory of certificates, to trust instead of the system's |

## What a page may do

- Only http and https are fetched or followed. A secure page loads nothing
  over http, and a redirect never leaves https for http.
- A public page reaches nothing on this machine or its network, by name or by
  the address a name leads to.
- An image is decoded only when its type and its first bytes agree.
- A page, its stylesheets and its images are limited in size, number, time and
  decoded pixels: [`docs/limits.md`](../../docs/limits.md), Browser.
- A page the view cannot show is dropped for a message; the browser goes on.

### Certificates

Always verified, against one source chosen at start and named on the start
page's status line and in the log:

1. `tls.ca_path`, when not empty: an absolute path. With OpenSSL a directory
   needs `c_rehash` names. Nothing else is trusted; if it does not exist, no
   secure page opens.
2. Else the system store: `SSL_CERT_FILE` and `SSL_CERT_DIR` when either is
   set, else the platform's bundle or directory.
3. Else, when the platform's store yields no certificate or was cut short at
   one of AHT's limits, the Mozilla roots built into the browser
   ([`vendor/mozilla-ca/`](../../vendor/mozilla-ca/VENDORED_SOURCES.md)),
   refreshed with `tools/refresh_ca_bundle.sh`.

When what was asked for cannot be had, nothing is trusted and no secure page
opens: a settings file that is not a JSON object, a `tls.ca_path` that is not
a string or not absolute, `SSL_CERT_FILE` or `SSL_CERT_DIR` set but yielding
no certificate or cut short.
