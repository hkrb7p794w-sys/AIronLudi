// Amtliche Luftbilder für die 3D-Ansicht: je Kachel der erste Dienst, der dort ein Bild hat; sonst bleibt die
// gezeichnete Landschaft sichtbar. Alle Dienste sind offen, ohne Schlüssel, und verlangen nur die Quellenangabe.
window.ridePhotos = (() => {
  const wms = (base, layer) => `${base}${base.includes('?') ? '&' : '?'}SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&LAYERS=${layer}` +
    '&STYLES=&CRS=EPSG:3857&BBOX={bbox}&WIDTH=256&HEIGHT=256&FORMAT=image/jpeg';
  const wmts = (base, layer, style, set) => `${base}?SERVICE=WMTS&REQUEST=GetTile&VERSION=1.0.0&LAYER=${layer}&STYLE=${style}` +
    `&FORMAT=image/jpeg&TILEMATRIXSET=${set}&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}`;
  // [Quellenangabe, [West, Süd, Ost, Nord], Adresse]
  const services = [
    ['Beeldmateriaal.nl', [3.3, 50.75, 7.23, 53.6], 'https://service.pdok.nl/hwh/luchtfotorgb/wmts/v1_0/Actueel_ortho25/EPSG:3857/{z}/{x}/{y}.jpeg'],
    ['Digitaal Vlaanderen', [2.54, 50.68, 5.92, 51.51], wms('https://geo.api.vlaanderen.be/OMWRGBMRVL/wms', 'Ortho')],
    ['Bayerische Vermessungsverwaltung', [8.97, 47.27, 13.84, 50.57], 'https://wmtsod1.bayernwolke.de/wmts/by_dop/smerc/{z}/{x}/{y}'],
    ['LGL, www.lgl-bw.de', [7.5, 47.53, 10.5, 49.8], wms('https://owsproxy.lgl-bw.de/owsproxy/ows/WMS_LGL-BW_ATKIS_DOP_20_C', 'IMAGES_DOP_20_RGB')],
    ['HVBG', [7.77, 49.39, 10.24, 51.66], wms('https://www.gds-srv.hessen.de/cgi-bin/lika-services/ogc-free-images.ows', 'he_dop20_rgb')],
    ['Geobasis NRW', [5.86, 50.32, 9.47, 52.54], wms('https://www.wms.nrw.de/geobasis/wms_nw_dop', 'nw_dop_rgb')],
    ['GeoBasis-DE/LVermGeoRP', [6.11, 48.96, 8.51, 50.95], wms('https://geo4.service24.rlp.de/wms/rp_dop20.fcgi', 'rp_dop20')],
    ['GeoBasis DE/LVGL-SL', [6.35, 49.11, 7.41, 49.64], wms('https://geoportal.saarland.de/freewms/dop2023', 'sl_dop20_rgb')],
    ['LGLN', [6.6, 51.29, 11.6, 53.9], wms('https://opendata.lgln.niedersachsen.de/doorman/noauth/dop_wms', 'ni_dop20')],
    ['GDI-Th', [9.87, 50.2, 12.66, 51.65], wms('https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP', 'th_dop')],
    ['GeoSN', [11.87, 50.17, 15.05, 51.69], wms('https://geodienste.sachsen.de/wms_geosn_dop-rgb/guest', 'sn_dop_020')],
    ['GeoBasis-DE/LGB', [11.26, 51.36, 14.77, 53.56], wms('https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms', 'bebb_dop20c')],
    ['GeoBasis-DE/M-V', [10.59, 53.11, 14.42, 54.69], wms('https://www.geodaten-mv.de/dienste/adv_dop', 'mv_dop')],
    ['basemap.at', [9.52, 46.37, 17.17, 49.03], 'https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/{z}/{y}/{x}.jpeg'],
    ['swisstopo', [5.95, 45.81, 10.5, 47.81], 'https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.swissimage/default/current/3857/{z}/{x}/{y}.jpeg'],
    ['IGN Frankreich', [-5.2, 41.3, 9.62, 51.1], wmts('https://data.geopf.fr/wmts', 'ORTHOIMAGERY.ORTHOPHOTOS', 'normal', 'PM')],
    ['PNOA IGN España', [-18.2, 27.6, 4.4, 43.8], wmts('https://www.ign.es/wmts/pnoa-ma', 'OI.OrthoimageCoverage', 'default', 'GoogleMapsCompatible')],
  ];
  const longitude = (x, z) => (x / 2 ** z) * 360 - 180;
  const latitude = (y, z) => (Math.atan(Math.sinh(Math.PI * (1 - (2 * y) / 2 ** z))) * 180) / Math.PI;
  const covers = ([, [west, south, east, north]], lng, lat) => lng > west && lng < east && lat > south && lat < north;

  /// Außerhalb ihres Gebiets liefern die Dienste einfarbige Kacheln (weiß, schwarz oder grau).
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 8;
  const pen = canvas.getContext('2d', { willReadFrequently: true });
  async function blank(data) {
    const image = await createImageBitmap(new Blob([data]));
    pen.clearRect(0, 0, 8, 8);
    pen.drawImage(image, 0, 0, 8, 8);
    image.close();
    const pixels = pen.getImageData(0, 0, 8, 8).data;
    let extreme = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      const light = Math.min(pixels[i], pixels[i + 1], pixels[i + 2]), dark = Math.max(pixels[i], pixels[i + 1], pixels[i + 2]);
      if (light > 250 || dark < 3 || pixels[i + 3] < 250) extreme++;
    }
    return extreme > 56;
  }

  let empty = null;
  const nothing = () => (empty ??= new Promise((done) => {
    const none = document.createElement('canvas');
    none.width = none.height = 1;
    none.toBlob((blob) => blob.arrayBuffer().then(done));
  }));

  const failures = new Map();
  async function load({ url }, abort) {
    const [z, x, y] = url.replace('photo://', '').split('/').map(Number);
    const lng = longitude(x + 0.5, z), lat = latitude(y + 0.5, z);
    const world = 40075016.6856, size = world / 2 ** z, west = x * size - world / 2, north = world / 2 - y * size;
    const bbox = [west, north - size, west + size, north].join(',');
    for (const service of services) {
      const [credit, , address] = service;
      // Ein Dienst, der mehrfach nicht antwortet, wird für diese Fahrt übersprungen.
      if (!covers(service, lng, lat) || (failures.get(credit) || 0) > 5) continue;
      try {
        const reply = await fetch(address.replace('{z}', z).replace('{x}', x).replace('{y}', y).replace('{bbox}', bbox), { signal: abort.signal });
        if (!reply.ok || !(reply.headers.get('content-type') || '').startsWith('image/')) {
          if (reply.status >= 500) failures.set(credit, (failures.get(credit) || 0) + 1);
          continue;
        }
        const data = await reply.arrayBuffer();
        if (await blank(data)) continue;
        failures.delete(credit);
        if (!credits.has(credit)) {
          credits.add(credit);
          if (photos.onCredit) photos.onCredit([...credits].join(', '));
        }
        return { data };
      } catch (error) {
        if (abort.signal.aborted) throw error;
        failures.set(credit, (failures.get(credit) || 0) + 1);
      }
    }
    return { data: (await nothing()).slice(0) };
  }

  const credits = new Set();
  maplibregl.addProtocol('photo', load);
  const photos = { credits, onCredit: null };
  return photos;
})();
