(function () {
  var all = document.querySelectorAll('*');
  var imgs = [].slice.call(document.images);
  var px = 0, big = 0;
  imgs.forEach(function (i) { var n = i.naturalWidth * i.naturalHeight; px += n; if (n > 250000) big++; });
  var frames = [].slice.call(document.querySelectorAll('iframe')).map(function (f) { try { return new URL(f.src, location.href).host; } catch (e) { return '?'; } });
  var hosts = {};
  performance.getEntriesByType('resource').forEach(function (r) { try { var h = new URL(r.name).host; hosts[h] = (hosts[h] || 0) + (r.transferSize || 0); } catch (e) {} });
  return JSON.stringify({
    nodes: all.length, images: imgs.length, imagePxMillions: Math.round(px / 1e5) / 10, bigImages: big,
    svg: document.querySelectorAll('svg').length, canvas: document.querySelectorAll('canvas').length,
    video: document.querySelectorAll('video').length, iframes: frames, scripts: document.scripts.length,
    resourceMB: Math.round(Object.values(hosts).reduce(function (a, b) { return a + b; }, 0) / 1e5) / 10,
    hostsMB: Object.keys(hosts).sort(function (a, b) { return hosts[b] - hosts[a]; }).slice(0, 6).map(function (h) { return h + ' ' + Math.round(hosts[h] / 1e4) / 100; })
  });
})()
