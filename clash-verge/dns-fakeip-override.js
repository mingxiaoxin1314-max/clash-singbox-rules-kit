/**
 * Clash Verge Rev (Mihomo / Clash Meta) 全局扩展覆写脚本
 * 功能：
 *   1. 启用 Fake-IP DNS 与 dns-hijack，防止本地与代理环境下的 DNS 泄漏
 *   2. 放行 macOS AirDrop / Bonjour / mDNS (*.local) 及局域网内网段
 *   3. 注入基础国内直连与海外分流规则，保留原订阅节点与策略组
 *
 * 使用方式：
 *   Clash Verge Rev -> 订阅 -> 右键订阅 -> 编辑扩展脚本 (Script)，粘贴本文件内容保存即可。
 */

function main(config, profileName) {
  if (!config || typeof config !== 'object') {
    return config;
  }

  // 1. 解析主代理策略组名称，兼容不同机场订阅命名
  const targetGroup = resolvePrimaryProxyGroup(config);

  // 2. 配置防泄漏 DNS（Fake-IP 模式 + 分流解析策略）
  const domesticDns = [
    'https://dns.alidns.com/dns-query',
    'https://doh.pub/dns-query',
  ];
  const foreignDns = [
    'https://dns.google/dns-query',
    'https://cloudflare-dns.com/dns-query',
  ];

  config.dns = {
    ...(config.dns || {}),
    enable: true,
    listen: '0.0.0.0:1053',
    ipv6: false,
    'respect-rules': true,
    'enhanced-mode': 'fake-ip',
    'fake-ip-range': '198.18.0.1/16',
    'fake-ip-filter': mergeUnique(config.dns?.['fake-ip-filter'], [
      '*.lan',
      '*.local',
      '*.localhost',
      '*.localdomain',
      'localhost.ptlogin2.qq.com',
      'localhost.sec.qq.com',
      'WORKGROUP',
      'time.*.com',
      'time.*.gov',
      'time.*.edu.cn',
      'time.*.apple.com',
      'ntp.*.com',
      'swscan.apple.com',
      'mesu.apple.com',
      '+.stun.*.*',
      '+.stun.*.*.*',
      '+.msftconnecttest.com',
      '+.msftncsi.com',
      '*.mcdn.bilivideo.cn',
      '+.srv.nintendo.net',
      '+.stun.playstation.net',
      'xbox.*.microsoft.com',
      '+.xboxlive.com',
    ]),
    'default-nameserver': ['223.5.5.5', '119.29.29.29'],
    'proxy-server-nameserver': domesticDns,
    nameserver: domesticDns,
    'nameserver-policy': {
      ...(config.dns?.['nameserver-policy'] || {}),
      'geosite:cn,private': domesticDns,
      'geosite:geolocation-!cn': foreignDns,
    },
  };

  // 3. 配置 TUN 模式的 DNS 劫持（保留用户原有的 TUN 开关状态）
  config.tun = {
    ...(config.tun || {}),
    stack: config.tun?.stack || 'mixed',
    'auto-route': true,
    'auto-detect-interface': true,
    'strict-route': true,
    'dns-hijack': mergeUnique(config.tun?.['dns-hijack'], [
      'any:53',
      'tcp://any:53',
    ]),
  };

  // 4. 配置域名嗅探，跳过本地与 Apple 推送域名
  config.sniffer = {
    ...(config.sniffer || {}),
    enable: true,
    'parse-pure-ip': true,
    'override-destination': false,
    sniff: {
      HTTP: {
        ports: [80, '8080-8880'],
        'override-destination': true,
      },
      TLS: {
        ports: [443, 8443],
      },
      QUIC: {
        ports: [443, 8443],
      },
    },
    'skip-domain': mergeUnique(config.sniffer?.['skip-domain'], [
      'Mijia Cloud',
      '+.push.apple.com',
      '*.local',
      '*.lan',
    ]),
  };

  // 5. 前置局域网 / macOS AirDrop / mDNS 直连规则，确保内网设备与隔空投送不受影响
  const localBypassRules = [
    'DOMAIN-SUFFIX,local,DIRECT',
    'DOMAIN-SUFFIX,lan,DIRECT',
    'DOMAIN-SUFFIX,localhost,DIRECT',
    'DOMAIN-SUFFIX,home.arpa,DIRECT',
    'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
    'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
    'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
    'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
    'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
    'IP-CIDR,224.0.0.0/4,DIRECT,no-resolve',
    'GEOIP,LAN,DIRECT,no-resolve',
  ];

  const existingRules = Array.isArray(config.rules) ? config.rules : [];
  const filteredExisting = existingRules.filter(
    (rule) => !localBypassRules.includes(rule)
  );

  // 若原配置几乎没有规则，则补充基础国内外分流兜底
  const fallbackRules =
    filteredExisting.length === 0
      ? [
          'GEOSITE,cn,DIRECT',
          'GEOIP,CN,DIRECT',
          `MATCH,${targetGroup}`,
        ]
      : [];

  config.rules = [...localBypassRules, ...filteredExisting, ...fallbackRules];

  return config;
}

/**
 * 自动识别主代理策略组名称
 */
function resolvePrimaryProxyGroup(config) {
  const groups = Array.isArray(config['proxy-groups'])
    ? config['proxy-groups']
    : [];
  const preferredNames = [
    '节点选择',
    'PROXY',
    'Proxy',
    '🚀 节点选择',
    'Select',
  ];

  for (const name of preferredNames) {
    if (groups.some((g) => g && g.name === name)) {
      return name;
    }
  }

  const firstSelect = groups.find((g) => g && g.type === 'select' && g.name);
  return firstSelect ? firstSelect.name : 'DIRECT';
}

/**
 * 合并并去重数组
 */
function mergeUnique(baseList, extraList) {
  const set = new Set(Array.isArray(baseList) ? baseList : []);
  for (const item of extraList) {
    set.add(item);
  }
  return Array.from(set);
}
