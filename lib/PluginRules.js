// Index exact app matches once. Broad rules and the app's own list retain
// their original order, even when plugins interleave the two kinds of rule.
function compile(rows) {
  var index = {all:[], apps:Object.create(null)}
  var order = 0
  for (var row of rows) {
    if (!row.enabled || row.error) continue
    for (var rule of row.manifest.rules) {
      var key = rule.match.appKey
      var list = index.all
      if (key !== undefined) {
        if (!index.apps[key]) index.apps[key] = []
        list = index.apps[key]
      }
      list.push({order:order++,owner:row.manifest.name,id:row.manifest.id,
        match:rule.match,decisions:Object.entries(rule.decide)})
    }
  }
  return index
}

function decide(index, entry, appKey) {
  var result = {owners:{},ownerIds:{}}
  var general = index.all
  var specific = index.apps[appKey] || []
  var g = 0, s = 0, missing = 3
  while (g < general.length || s < specific.length) {
    var rule = s >= specific.length || (g < general.length && general[g].order < specific[s].order)
      ? general[g++] : specific[s++]
    var m = rule.match
    if ((m.category !== undefined && m.category !== entry.category) ||
        (m.source !== undefined && m.source !== entry.source) ||
        (m.urgency !== undefined && m.urgency !== entry.urgency) ||
        (m.isMedia !== undefined && m.isMedia !== entry.isMedia)) continue
    for (var decision of rule.decisions) {
      var field = decision[0]
      if (result[field] !== undefined) continue
      result[field] = decision[1]
      result.owners[field] = rule.owner
      result.ownerIds[field] = rule.id
      if (--missing === 0) return result
    }
  }
  return result
}
