.pragma library

var ADDRESS_RE = /^(0x)?[0-9a-fA-F]+$/

function normalizeAddress(value) {
  var text = String(value || "")
  if (!ADDRESS_RE.test(text)) return ""
  return text.indexOf("0x") === 0 ? text : "0x" + text
}

function fileUrl(path) {
  var text = String(path || "")
  if (text.charAt(0) !== "/") return ""
  return "file://" + text.split("/").map(encodeURIComponent).join("/")
}

function monitorBox(monitor) {
  var scale = Number(monitor.scale) || 1
  var w = Number(monitor.width) / scale
  var h = Number(monitor.height) / scale
  if ((Number(monitor.transform) || 0) % 2 === 1) {
    var swap = w
    w = h
    h = swap
  }
  return { x: Number(monitor.x) || 0, y: Number(monitor.y) || 0, w: w, h: h, scale: scale }
}

function buildState(payload, focusedName) {
  payload = payload || {}
  var monitors = payload.monitors || []
  var monitor = null
  for (var m = 0; m < monitors.length && !monitor; m++) {
    if (focusedName ? monitors[m].name === focusedName : monitors[m].focused) monitor = monitors[m]
  }
  if (!monitor && !focusedName) monitor = monitors[0]
  if (!monitor) return null

  var box = monitorBox(monitor)
  var activeId = monitor.activeWorkspace ? monitor.activeWorkspace.id : null
  var byId = {}
  var spaces = (payload.workspaces || []).filter(function(workspace) {
    return workspace.id > 0 && workspace.monitorID === monitor.id
  }).sort(function(a, b) { return a.id - b.id }).map(function(workspace) {
    var space = { id: workspace.id, name: "Desktop " + workspace.name, active: workspace.id === activeId, windows: [] }
    byId[workspace.id] = space
    return space
  })

  var clients = (payload.clients || []).slice().sort(function(a, b) {
    return (b.focusHistoryID || 0) - (a.focusHistoryID || 0)
  })
  clients.forEach(function(client) {
    if (client.mapped === false || client.hidden === true || !client.workspace || !client.at || !client.size) return
    var space = byId[client.workspace.id]
    var address = normalizeAddress(client.address)
    if (!space || !address || !(client.size[0] > 0) || !(client.size[1] > 0)) return
    space.windows.push({
      address: address,
      app: String(client.class || ""),
      title: String(client.title || ""),
      x: client.at[0] - box.x,
      y: client.at[1] - box.y,
      w: client.size[0],
      h: client.size[1]
    })
  })

  return { box: box, spaces: spaces, activeId: activeId, freeId: freeWorkspaceId(payload.workspaces || [], spaces, activeId) }
}

// Omarchy gives each monitor its own block of ten workspace ids, and numbers
// them 1 to 10 there. 0 when the active workspace is outside any block.
function slotWorkspaceId(activeId, slot) {
  return activeId > 0 ? Math.floor((activeId - 1) / 10) * 10 + slot : 0
}

// A new workspace goes after the monitor's last, or in the first gap. 0 when
// the block is full.
function freeWorkspaceId(workspaces, spaces, activeId) {
  const first = slotWorkspaceId(activeId, 1)
  if (!first) return 0
  const last = first + 9
  const taken = new Set(workspaces.map(workspace => workspace.id))
  const highest = Math.max(first - 1, ...spaces.map(space => space.id).filter(id => id >= first && id <= last))
  for (let id = highest + 1; id <= last; id++) if (!taken.has(id)) return id
  for (let id = first; id <= last; id++) if (!taken.has(id)) return id
  return 0
}

function activeWindows(state) {
  if (!state) return []
  var space = state.spaces.filter(function(s) { return s.active })[0]
  return space ? space.windows : []
}

function sameWindow(a, b) {
  return a.address === b.address && a.app === b.app && a.title === b.title &&
    a.x === b.x && a.y === b.y && a.w === b.w && a.h === b.h
}

function sameSpace(a, b) {
  return a.id === b.id && a.name === b.name && a.active === b.active &&
    a.windows.length === b.windows.length &&
    a.windows.every((win, i) => sameWindow(win, b.windows[i]))
}

// Preserve delegate identity (and attached captures) across snapshots.
function reconcile(model, items, key, equal) {
  for (let i = 0; i < items.length; i++) {
    const item = items[i]
    let j = i
    while (j < model.count && model.get(j).uid !== item[key]) j++
    if (j === model.count) {
      model.insert(i, {uid: item[key], entry: item})
    } else {
      if (j !== i) model.move(j, i, 1)
      if (!equal(model.get(i).entry, item)) model.setProperty(i, "entry", item)
    }
  }
  if (model.count > items.length) model.remove(items.length, model.count - items.length)
}

function splitRows(items, count) {
  var total = 0
  items.forEach(function(item) { total += item.w })
  var target = total / count
  var rows = [[]]
  var width = 0
  items.forEach(function(item) {
    var row = rows[rows.length - 1]
    if (row.length > 0 && rows.length < count && width + item.w / 2 > target) {
      rows.push([item])
      width = item.w
    } else {
      row.push(item)
      width += item.w
    }
  })
  return rows
}

function spread(windows, areaW, areaH, gap, maxScale) {
  var items = (windows || []).slice().sort(function(a, b) {
    return (a.x + a.w / 2) - (b.x + b.w / 2) || a.y - b.y
  })
  if (items.length === 0 || !(areaW > 0) || !(areaH > 0)) return {}

  var best = null
  for (var count = 1; count <= items.length; count++) {
    var rows = splitRows(items, count)
    var widest = 1
    var freeW = areaW
    var heights = 0
    rows.forEach(function(row) {
      var width = 0
      var height = 0
      row.forEach(function(item) {
        width += item.w
        height = Math.max(height, item.h)
      })
      freeW = Math.min(freeW, areaW - (row.length - 1) * gap)
      widest = Math.max(widest, width)
      heights += height
    })
    var scale = Math.min(maxScale, freeW / widest, (areaH - (rows.length - 1) * gap) / heights)
    if (!best || scale > best.scale) best = { scale: scale, rows: rows, heights: heights }
  }

  var placed = {}
  var fit = Math.max(0.01, best.scale)
  var totalH = best.heights * fit + (best.rows.length - 1) * gap
  var y = (areaH - totalH) / 2
  best.rows.forEach(function(row) {
    var rowW = (row.length - 1) * gap
    var rowH = 0
    row.forEach(function(item) {
      rowW += item.w * fit
      rowH = Math.max(rowH, item.h * fit)
    })
    var x = (areaW - rowW) / 2
    row.forEach(function(item) {
      var w = item.w * fit
      var h = item.h * fit
      placed[item.address] = { x: x, y: y + (rowH - h) / 2, w: w, h: h }
      x += w + gap
    })
    y += rowH + gap
  })
  return placed
}

function focusWindowRequest(address) {
  var safe = normalizeAddress(address)
  return safe ? 'hl.dsp.focus({ window = "address:' + safe + '" })' : ""
}

function focusWorkspaceRequest(id) {
  var value = Number(id)
  return Number.isInteger(value) && value > 0 ? 'hl.dsp.focus({ workspace = "' + value + '" })' : ""
}

// Leaves focus where it is, so the overview can stay open.
function moveWindowRequest(address, id) {
  const safe = normalizeAddress(address)
  const value = Number(id)
  return safe && Number.isInteger(value) && value > 0
    ? 'hl.dsp.window.move({ workspace = "' + value + '", follow = false, window = "address:' + safe + '" })' : ""
}
