.pragma library

function characters(value) {
    return value.match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\s\S]/g) || []
}

// Preserve the unchanged suffix when a paste in the middle exceeds the limit.
function limit(value, previous, maximum) {
    if (value.length <= maximum) return value
    var points = characters(value)
    if (points.length <= maximum) return value
    var old = characters(previous)
    var suffix = 0
    while (suffix < Math.min(maximum, old.length) &&
           old[old.length - 1 - suffix] === points[points.length - 1 - suffix]) ++suffix
    return points.slice(0, maximum - suffix).concat(points.slice(points.length - suffix)).join("")
}
