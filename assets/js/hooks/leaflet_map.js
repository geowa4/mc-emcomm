import L from "./leaflet"

// Read-only map: renders every marker in data-markers (JSON array of
// {lat, lng, title, radius_m}) plus a geofence-radius circle when
// radius_m is given (operation locations, §9 "Operations"), and every route
// in data-routes (JSON array of {name, color, lines}, each line a list of
// [lat, lng] pairs — GPX routes, §31). Used for operation detail, inventory
// sighting maps, and the net console's live roster map.

// Names come from member-entered text and uploaded files, so popups are built
// as text nodes: a string passed to bindPopup would be parsed as HTML.
const popupText = text => {
  const el = document.createElement("span")
  el.textContent = text
  return el
}

const LeafletMap = {
  mounted() {
    this.map = L.map(this.el)

    L.tileLayer(this.el.dataset.tileUrl || "https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
      maxZoom: 19,
      attribution: "&copy; OpenStreetMap contributors",
    }).addTo(this.map)

    this.layerGroup = L.layerGroup().addTo(this.map)
    this.render()
  },

  updated() {
    this.render()
  },

  render() {
    this.layerGroup.clearLayers()
    const markers = JSON.parse(this.el.dataset.markers || "[]")
    const routes = JSON.parse(this.el.dataset.routes || "[]")
    const bounds = []

    // Routes first, so markers and their circles are drawn on top.
    routes.forEach(r => {
      const line = L.polyline(r.lines, {color: r.color, weight: 4, opacity: 0.85})
      if (r.name) line.bindPopup(popupText(r.name))
      line.addTo(this.layerGroup)
      r.lines.forEach(points => points.forEach(p => bounds.push(p)))
    })

    markers.forEach(m => {
      const latlng = [m.lat, m.lng]
      bounds.push(latlng)

      const marker = L.marker(latlng, {alt: m.title || "Marker"})
      if (m.title) marker.bindPopup(popupText(m.title))
      marker.addTo(this.layerGroup)

      if (m.radius_m) {
        L.circle(latlng, {radius: m.radius_m, color: "#FD4F00", fillOpacity: 0.08}).addTo(
          this.layerGroup,
        )
      }
    })

    if (bounds.length === 0) {
      this.map.setView([43.1566, -77.6088], 10)
    } else if (bounds.length === 1) {
      this.map.setView(bounds[0], 15)
    } else {
      this.map.fitBounds(bounds, {padding: [24, 24]})
    }
  },

  destroyed() {
    this.map && this.map.remove()
  },
}

export default LeafletMap
