// These are inputs only. All results come from the compiled MoonBit module.
export const resources = [
  'Script', 'Image', 'Stylesheet', 'Object', 'XmlHttpRequest', 'Subdocument',
  'Font', 'Media', 'WebSocket', 'WebRtc', 'Ping', 'WebBundle', 'Other',
  'Popup', 'Document',
];

const checkout = {
  url: 'https://cdn.example.net/login.js',
  source_url: 'https://shop.example.org/checkout',
  resource: 'Script',
  party_mode: 'auto',
  psl_rules: 'com\nnet\norg\nuk\nco.uk',
  strict_mode: false,
};
const block = '||cdn.example.net^$script,third-party';
const login = '@@||cdn.example.net/login.js$script';
const shop = [
  'shop.example.org##.promo',
  'shop.example.org##.account',
  'shop.example.org#@#.account',
];
const widget = [
  'widget.js$script',
  '##.ad-slot',
  'embed.partner.net##.frame-note',
  'embed.partner.net#@#.frame-note',
];

export const presets = [
  {
    ...checkout,
    old_rules: [block, login, ...shop].join('\n'),
    new_rules: [block, ...shop].join('\n'),
  },
  {
    ...checkout,
    url: 'https://cdn.other.co.uk/fonts/sans.woff2',
    source_url: 'https://shop.co.uk/catalog',
    resource: 'Font',
    old_rules: '||cdn.other.co.uk^$~image,script,third-party',
    new_rules: '||cdn.other.co.uk^$script,~image,third-party',
  },
  {
    ...checkout,
    url: 'https://news.example.org/story.css',
    source_url: 'https://news.example.org/story',
    resource: 'Stylesheet',
    old_rules: '##.banner\nnews.example.org##.account',
    new_rules: [
      '@@||news.example.org^$generichide',
      '##.banner',
      'news.example.org##.local',
      'news.example.org##.account',
      'news.example.org#@#.account',
    ].join('\n'),
  },
  {
    ...checkout,
    source_url: 'https://news.example.org/story',
    iframe_url: 'https://embed.partner.net/widget',
    iframe_party_mode: 'auto',
    url: 'https://cdn.tracker.org/widget.js',
    old_rules: widget.join('\n'),
    new_rules: [
      ...widget,
      '@@||news.example.org^$genericblock',
      '@@||embed.partner.net^$generichide',
    ].join('\n'),
  },
  {
    ...checkout,
    old_rules: [block, login, '##.promo'].join('\n'),
    new_rules: [
      '[Adblock Plus 2.0]',
      block,
      '@@||cdn.example.net/login.js$redirect=noop',
      'pixel$domain=bad..test',
      '##.promo',
      'shop.example.org#@#.promo',
      '##.promo',
    ].join('\n'),
  },
];
