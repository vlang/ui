# router

`ui.router` provides declarative URL/view route matching with named path parameters, trailing wildcard catch-alls, strict RFC 3986 percent-decoding, reverse path construction, and a bounded copy-on-write navigation history stack. It is opt-in: nothing else in `ui` imports it, it has zero imports, and it keeps no global mutable state.

## Example

```v
import ui.router

fn main() {
	mut r := router.new_router()
	r.add_all([
		router.RouteDef{ name: 'home', pattern: '/' },
		router.RouteDef{ name: 'user_new', pattern: '/users/new' },
		router.RouteDef{ name: 'user_detail', pattern: '/users/:id' },
		router.RouteDef{ name: 'files', pattern: '/files/*path' },
	])!

	mut nav := router.new_navigator(r, '/users/42?tab=activity#top', 64)!
	assert nav.current().name == 'user_detail'
	assert nav.current().params['id'] == '42'
	assert nav.current().query['tab'] == 'activity'
	assert nav.current().fragment == 'top'

	url := r.build_path('files', {
		'path': 'docs/v ui/readme.md'
	})!
	assert url == '/files/docs/v%20ui/readme.md'
	nav.push(url)!
	assert nav.current().name == 'files'
	assert nav.back()!.name == 'user_detail'
}
```

## Semantics

- **Deterministic priority:** When multiple routes match a path, static segments outrank `:param` segments, which outrank trailing `*wildcard` segments left-to-right; an exact route outranks a trailing empty wildcard (for example `/files` beats `/files/*path` on `/files`), and earlier registration breaks remaining ties. Leading `:` and `*` mark parameter and wildcard segments; internal `:` or `*` in static segments (such as `/asset:v1`) stay literal.
- **Strict RFC 3986 decoding:** Path segments, query keys/values, and fragments decode `%XX` sequences (`+` remains literal `+`) and fail closed on truncated or invalid hex escapes, empty or dot path segments (`//`, `.`, `..`, `%2e%2e`), empty query pairs or keys (`?a=1&`, `?=1`), invalid UTF-8, ASCII and Unicode `White_Space` in route names/patterns/raw URLs, NUL bytes, ASCII controls, DEL, and Unicode C1 controls (`U+0080..U+009F`). Wildcard captures refuse segments containing decoded `/` (such as `%2F`) so captures round-trip cleanly; `:param` keeps `%2F` as one opaque segment. Duplicate query keys resolve last-wins.
- **Reverse path building:** `build_path(name, params)` percent-encodes static, `:param`, and `*wildcard` segments using RFC 3986 unreserved characters and fails closed on unknown routes, missing parameters (including wildcard keys; pass `''` for an empty wildcard), empty/dot segments, or oversized paths.
- **Copy-on-write navigation:** `Router` and `Navigator` copy-on-write on mutation and clone returned `RouteMatch` maps so value copies stay isolated. `add_all` is atomic on error, `push` discards forward history and enforces `max_history`, and failed `push`/`replace` calls leave navigation state unchanged. `new_navigator` borrows the router and keeps its own copy of the routes, so programs built with `-ownership` can keep using the router afterward.
