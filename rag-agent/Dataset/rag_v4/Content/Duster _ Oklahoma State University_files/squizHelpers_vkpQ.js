function addBlankDesign(url) {
  if (url.includes('SQ_DESIGN_NAME=')) return url;

  return url.includes('?')
    ? url + (url.endsWith('?') || url.endsWith('&') ? '' : '&') + 'SQ_DESIGN_NAME=blank'
    : url + '?SQ_DESIGN_NAME=blank';
}

function addBlankPaintLayout(url) {
  if (url.includes('SQ_PAINT_LAYOUT_NAME=')) return url;

  return url.includes('?')
    ? url + (url.endsWith('?') || url.endsWith('&') ? '' : '&') + 'SQ_PAINT_LAYOUT_NAME=blank'
    : url + '?SQ_PAINT_LAYOUT_NAME=blank';
}
