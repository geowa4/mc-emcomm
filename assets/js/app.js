// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/mc_emcomm"
import topbar from "../vendor/topbar"
import Hooks from "./hooks"
import Uploaders from "./uploaders"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
// No longPollFallbackMs: the endpoint disables the long-poll transport
// (SPEC.md §24, CVE-2026-32689). With a fallback configured, any
// WebSocket that failed to open and answer a ping within the threshold made
// phoenix.js switch the page to long polling permanently, which 404s here,
// leaving LiveView stuck showing "Attempting to reconnect" until a reload.
const liveSocket = new LiveSocket("/live", Socket, {
  params: {_csrf_token: csrfToken, tz_offset_minutes: -new Date().getTimezoneOffset()},
  hooks: {...colocatedHooks, ...Hooks},
  uploaders: Uploaders,
  dom: {
    // The Modal hook opens <dialog>s with showModal(), which sets an `open`
    // attribute the server never renders. Without this, the first patch after
    // opening (typing into a phx-change form, say) strips the attribute, the
    // browser closes the dialog, and the hook reports it as cancelled.
    onBeforeElUpdated(from, to) {
      if (from.tagName === "DIALOG" && from.open && !to.hasAttribute("open")) {
        to.setAttribute("open", "")
      }
      // The server never renders the file a file input holds, so a patch empties
      // the input ("No file chosen") although the upload is still pending. Keep
      // the file for as long as the server has an entry for it. In the other
      // direction, a failed upload empties the input while LiveView's pending copy
      // of it (`to`) still holds the file. A script may not write a file name into
      // an input, and trying aborts the patch, so empty the copy too.
      if (from.type === "file") {
        if (from.files.length > 0 && to.dataset.phxActiveRefs) {
          to.files = from.files
        } else if (to.files.length > 0) {
          to.value = ""
        }
      }
    },
  },
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// <details class="dropdown"> menus in the header: the browser handles opening
// them from the keyboard, but not closing them. Escape closes and returns
// focus to the summary; a click or Tab that leaves the menu closes it too.
const openDropdowns = () => document.querySelectorAll("details.dropdown[open]")
document.addEventListener("keydown", e => {
  if (e.key !== "Escape") return
  openDropdowns().forEach(details => {
    details.removeAttribute("open")
    const summary = details.querySelector("summary")
    summary && summary.focus()
  })
})
const closeDropdownsOutside = e => {
  openDropdowns().forEach(details => {
    if (!details.contains(e.target)) details.removeAttribute("open")
  })
}
document.addEventListener("click", closeDropdownsOutside)
document.addEventListener("focusin", closeDropdownsOutside)

// The print buttons on the ICS forms. The CSP forbids inline handlers.
window.addEventListener("mc:print", () => window.print())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

