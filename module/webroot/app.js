/* WorkBuddy KSU WebUI controller. Uses the KernelSU root shell bridge. */
(function () {
  'use strict';

  var WBCTL = '/data/adb/modules/workbuddy_ksu/bin/wbctl';
  var REPO = 'hhhmb763-collab/workbuddy-ksu-module';

  var state = null;
  var busy = false;
  var logTab = 'upstream';
  var adminShown = false;
  var adminInfo = null;
  var toastTimer = null;
  var currentPage = 'home';

  function $(id) { return document.getElementById(id); }

  function hasBridge() {
    return typeof ksu !== 'undefined' && ksu && typeof ksu.exec === 'function';
  }

  function toast(message, bad) {
    var el = $('toast');
    el.textContent = String(message || '');
    el.className = 'toast show' + (bad ? ' bad' : '');
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.className = 'toast'; }, bad ? 4200 : 2200);
  }

  function rawExec(command) {
    return new Promise(function (resolve, reject) {
      if (typeof ksu === 'undefined' || !ksu || typeof ksu.exec !== 'function') {
        reject(new Error('请在 KernelSU 管理器的模块 WebUI 中打开'));
        return;
      }
      var name = 'wb_cb_' + Date.now() + '_' + Math.floor(Math.random() * 1000000);
      var done = false;
      var timer = setTimeout(function () {
        if (done) return;
        done = true;
        try { delete window[name]; } catch (e) {}
        reject(new Error('命令超时'));
      }, 300000);
      window[name] = function (errno, stdout, stderr) {
        if (done) return;
        done = true;
        clearTimeout(timer);
        try { delete window[name]; } catch (e) {}
        resolve({ errno: Number(errno) || 0, stdout: String(stdout || ''), stderr: String(stderr || '') });
      };
      try {
        ksu.exec(command, '{}', name);
      } catch (e) {
        done = true;
        clearTimeout(timer);
        try { delete window[name]; } catch (e2) {}
        reject(e);
      }
    });
  }

  function wbctl(args) {
    return rawExec('sh ' + WBCTL + ' ' + args).then(function (res) {
      if (res.errno !== 0) {
        var msg = String(res.stderr || res.stdout || '').trim();
        throw new Error(msg || ('命令失败（退出码 ' + res.errno + '）'));
      }
      return String(res.stdout || '').trim();
    });
  }

  function lastLine(text) {
    var parts = String(text || '').split('\n').filter(function (x) { return x.trim(); });
    return parts.length ? parts[parts.length - 1].trim() : '';
  }

  function setInput(id, value, force) {
    var el = $(id);
    if (!el) return;
    if (!force && document.activeElement === el) return;
    if (el.value !== String(value)) el.value = String(value);
  }

  function shQuote(value) {
    return "'" + String(value == null ? '' : value).replace(/'/g, "'\\''") + "'";
  }

  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text).then(function () { return true; }, function () { return fallbackCopy(text); });
    }
    return Promise.resolve(fallbackCopy(text));
  }

  function fallbackCopy(text) {
    try {
      var ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      var ok = document.execCommand('copy');
      document.body.removeChild(ta);
      return ok;
    } catch (e) {
      return false;
    }
  }

  function renderTunnel() {
    if (!state) return;
    var running = !!state.tunnel_running;
    var runMode = state.tunnel_running_mode || '';
    var feature = !!state.tunnel_enabled;
    var autostart = !!state.tunnel_autostart;
    var savedMode = state.tunnel_mode || 'quick';
    var featureInput = $('tunnel-feature');
    if (featureInput && document.activeElement !== featureInput) featureInput.checked = feature;
    var body = $('tunnel-body');
    if (body) body.hidden = !feature;
    var dot = $('dot-tunnel');
    if (dot) dot.className = 'dot' + (running ? ' on' : '');
    var meta = '未运行';
    if (running) meta = '运行中 · ' + (runMode === 'named' ? '命名隧道' : '临时隧道');
    else if (feature && autostart) meta = '未运行 · 已开启自启动';
    if ($('meta-tunnel')) $('meta-tunnel').textContent = meta;
    var url = state.tunnel_url || '';
    var box = $('tunnel-url-box');
    if (box) {
      box.hidden = !(running && url);
      if (running && url) {
        $('tunnel-url').textContent = url;
        var open = $('tunnel-open');
        if (open) { open.href = url; open.hidden = false; }
      }
    }
    var target = 'http://127.0.0.1:' + state.manager_port;
    if ($('tunnel-target')) $('tunnel-target').textContent = target;
    if ($('tunnel-domain-port')) $('tunnel-domain-port').textContent = String(state.manager_port);
    var modeFocused = document.activeElement && document.activeElement.name === 'tunnel-mode';
    if (!modeFocused) {
      document.querySelectorAll('input[name="tunnel-mode"]').forEach(function (r) { r.checked = (r.value === savedMode); });
    }
    var auto = $('tunnel-autostart');
    if (auto && document.activeElement !== auto) auto.checked = autostart;
    setInput('tunnel-domain', state.tunnel_domain || '');
    var tokenInput = $('tunnel-token');
    if (tokenInput) tokenInput.placeholder = state.tunnel_token_set ? '已保存 Token（留空保持不变）' : '粘贴 Cloudflare Tunnel Token';
    var tokenHint = $('tunnel-token-hint');
    if (tokenHint) tokenHint.textContent = state.tunnel_token_set ? '已保存 Token（仅在本机保存，不回显内容）。' : '尚未保存 Token；Token 只会保存在本机（0600 权限），不会写入日志或在状态接口中回显。';
    var stop = $('btn-tunnel-stop');
    if (stop) stop.disabled = !running;
  }

  function renderStatus() {
    if (!state) return;
    $('version').textContent = state.version || '—';
    $('current-version').textContent = state.version || '—';

    ['upstream', 'manager'].forEach(function (svc) {
      var running = !!state[svc + '_running'];
      var listening = !!state[svc + '_listening'];
      var dot = $('dot-' + svc);
      dot.className = 'dot' + (listening ? ' on' : (running ? ' bad' : ''));
      var port = state[svc + '_port'];
      var pid = state[svc + '_pid'];
      var meta = '端口 ' + port + ' · ' + (running ? ('PID ' + pid) : '未运行');
      if (running && !listening) meta += ' · 未监听';
      $('meta-' + svc).textContent = meta;
      var startBtn = document.querySelector('.mini[data-service="' + svc + '"][data-action="start"]');
      var stopBtn = document.querySelector('.mini[data-service="' + svc + '"][data-action="stop"]');
      if (startBtn) startBtn.disabled = running && listening;
      if (stopBtn) stopBtn.disabled = !running && !listening;
    });

    if (document.activeElement !== $('autostart')) $('autostart').checked = !!state.autostart;
    setInput('port-upstream', state.upstream_port);
    setInput('port-manager', state.manager_port);

    var wh = $('watcher-hint');
    if (wh) wh.textContent = '热停用监听：' + (state.watcher_running ? '运行中' : '未运行') + ' · 控制代理：' + (state.agent_running ? '运行中' : '未运行');
    var url = 'http://127.0.0.1:' + state.manager_port + '/';
    var link = $('panel-link');
    link.textContent = url;
    link.href = url;
    renderTunnel();
  }

  function refreshStatus() {
    if (!hasBridge()) return Promise.resolve(null);
    return wbctl('status').then(function (out) {
      try {
        state = JSON.parse(out);
      } catch (e) {
        throw new Error('状态输出无法解析');
      }
      renderStatus();
      return state;
    }).catch(function (e) {
      toast('获取状态失败：' + e.message, true);
      return null;
    });
  }

  function doService(action, target) {
    if (busy) return;
    busy = true;
    var label = target === 'all' ? '全部服务' : (target === 'upstream' ? '网关' : '面板');
    var verb = action === 'start' ? '正在启动' : (action === 'stop' ? '正在停止' : '正在重启');
    toast(verb + label + '…');
    wbctl('service ' + action + ' ' + target).then(function (out) {
      toast(lastLine(out) || '完成');
    }).catch(function (e) {
      toast('操作失败：' + e.message, true);
    }).then(function () {
      busy = false;
      return refreshStatus();
    }).then(function () {
      loadLog();
    });
  }

  function loadLog() {
    if (!hasBridge()) { $('log-view').textContent = '请在 KernelSU WebUI 中打开'; return; }
    wbctl('logs ' + logTab + ' 150').then(function (out) {
      var pre = $('log-view');
      pre.textContent = out || '暂无日志';
      pre.scrollTop = pre.scrollHeight;
    }).catch(function (e) {
      $('log-view').textContent = '读取日志失败：' + e.message;
    });
  }

  function savePorts() {
    if (busy) return;
    var upText = $('port-upstream').value.trim();
    var mgText = $('port-manager').value.trim();
    if (!/^\d{1,5}$/.test(upText) || !/^\d{1,5}$/.test(mgText)) {
      toast('端口必须是 1-65535 的整数', true);
      return;
    }
    var up = Number(upText);
    var mg = Number(mgText);
    if (up < 1 || up > 65535 || mg < 1 || mg > 65535) {
      toast('端口必须在 1-65535 之间', true);
      return;
    }
    if (up === mg) {
      toast('网关端口和面板端口不能相同', true);
      return;
    }
    busy = true;
    var btn = $('btn-save-ports');
    btn.disabled = true;
    toast('正在应用新端口……');
    wbctl('set-ports ' + up + ' ' + mg).then(function (out) {
      toast(lastLine(out) || '端口已更新');
    }).catch(function (e) {
      toast('保存失败：' + e.message, true);
    }).then(function () {
      busy = false;
      btn.disabled = false;
      return refreshStatus();
    }).then(function (s) {
      if (s) {
        setInput('port-upstream', s.upstream_port, true);
        setInput('port-manager', s.manager_port, true);
      }
      loadLog();
    });
  }

  function toggleAdmin() {
    var btn = $('btn-toggle-admin');
    if (adminShown) {
      adminShown = false;
      adminInfo = null;
      $('admin-user').textContent = '—';
      $('admin-pass').textContent = '••••••••';
      btn.textContent = '显示';
      btn.setAttribute('aria-pressed', 'false');
      $('admin-hint').textContent = '已隐藏。凭据只在本页内存中保留，不写入日志。';
      return;
    }
    if (busy) return;
    busy = true;
    btn.disabled = true;
    wbctl('admin-info').then(function (out) {
      var obj = {};
      out.split('\n').forEach(function (line) {
        var i = line.indexOf('=');
        if (i > 0) obj[line.slice(0, i)] = line.slice(i + 1);
      });
      adminInfo = obj;
      adminShown = true;
      $('admin-user').textContent = obj.username || 'admin';
      if (obj.source === 'initial' && obj.password) {
        $('admin-pass').textContent = obj.password;
        $('admin-hint').textContent = '初始管理员密码来自本机数据目录；登录后建议在面板中修改。';
      } else if (obj.source === 'changed') {
        $('admin-pass').textContent = '已在面板中修改（无法读取明文）';
        $('admin-hint').textContent = '初始密码文件已被面板删除；请在面板设置中管理密码。';
      } else {
        $('admin-pass').textContent = '尚未生成';
        $('admin-hint').textContent = '请先启动面板，首次启动会生成管理员账号。';
      }
      btn.textContent = '隐藏';
      btn.setAttribute('aria-pressed', 'true');
    }).catch(function (e) {
      toast('读取失败：' + e.message, true);
    }).then(function () {
      busy = false;
      btn.disabled = false;
    });
  }

  function openPanel() {
    if (!state) { toast('尚未获取面板地址', true); return; }
    var wh = $('watcher-hint');
    if (wh) wh.textContent = '热停用监听：' + (state.watcher_running ? '运行中' : '未运行') + ' · 控制代理：' + (state.agent_running ? '运行中' : '未运行');
    var url = 'http://127.0.0.1:' + state.manager_port + '/';
    rawExec("am start -a android.intent.action.VIEW -d '" + url + "'").then(function (res) {
      if (res.errno !== 0) throw new Error(String(res.stderr || '').trim() || 'am start 失败');
      toast('已在浏览器中打开面板');
    }).catch(function () {
      toast('无法自动打开，请复制地址到浏览器：' + url, true);
    });
  }

  function tunnelForm() {
    var checked = document.querySelector('input[name="tunnel-mode"]:checked');
    return {
      mode: checked ? checked.value : 'quick',
      domain: ($('tunnel-domain').value || '').trim(),
      token: ($('tunnel-token').value || '').trim(),
      feature: !!(($('tunnel-feature') || {}).checked),
      autostart: !!(($('tunnel-autostart') || {}).checked)
    };
  }

  function validateTunnelForm(f) {
    if (f.domain && !/^[A-Za-z0-9.-]+\.[A-Za-z0-9.-]+$/.test(f.domain)) {
      toast('绑定域名格式不正确，例如 work.example.com', true);
      return false;
    }
    if (f.token && !/^[A-Za-z0-9._+/=-]{16,}$/.test(f.token)) {
      toast('Tunnel Token 格式不正确', true);
      return false;
    }
    return true;
  }

  function saveTunnelSettings(tokenOverride, keepInput) {
    if (busy) return;
    var f = tunnelForm();
    if (!validateTunnelForm(f)) return;
    var tokenArg = tokenOverride !== undefined ? tokenOverride : (f.token || '-');
    var cmd = 'tunnel-set ' + shQuote(f.mode) + ' ' + shQuote(f.feature ? '1' : '0') + ' ' +
      shQuote(f.autostart ? '1' : '0') + ' ' + shQuote(f.domain) + ' ' + shQuote(tokenArg);
    busy = true;
    toast('正在保存隧道设置…');
    wbctl(cmd).then(function (out) {
      toast(lastLine(out) || '隧道设置已保存');
      if (!keepInput) $('tunnel-token').value = '';
    }).catch(function (e) {
      toast('保存失败：' + e.message, true);
    }).then(function () {
      busy = false;
      refreshStatus();
    });
  }

  function startQuickTunnel() {
    if (busy) return;
    if (!tunnelForm().feature) {
      toast('请先开启内网穿透', true);
      return;
    }
    busy = true;
    toast('正在申请临时穿透，请稍候…');
    wbctl('tunnel-quick').then(function (out) {
      toast(lastLine(out) || '临时隧道已启动');
    }).catch(function (e) {
      toast('申请失败：' + e.message, true);
    }).then(function () {
      busy = false;
      refreshStatus();
      loadTunnelLog();
    });
  }

  function startNamedTunnel() {
    if (busy) return;
    var f = tunnelForm();
    if (!validateTunnelForm(f)) return;
    if (!f.feature) {
      toast('请先开启内网穿透', true);
      return;
    }
    if (!f.token && !(state && state.tunnel_token_set)) {
      toast('请先填写 Tunnel Token', true);
      return;
    }
    var tokenArg = f.token || '-';
    busy = true;
    toast('正在保存并启动命名隧道…');
    wbctl('tunnel-set ' + shQuote('named') + ' ' + shQuote('1') + ' ' +
        shQuote(f.autostart ? '1' : '0') + ' ' + shQuote(f.domain) + ' ' + shQuote(tokenArg))
      .then(function () {
        $('tunnel-token').value = '';
        return wbctl('tunnel-start named');
      })
      .then(function (out) {
        toast(lastLine(out) || '命名隧道已启动');
      })
      .catch(function (e) {
        toast('启动失败：' + e.message, true);
      })
      .then(function () {
        busy = false;
        refreshStatus();
        loadTunnelLog();
      });
  }

  function stopTunnel() {
    if (busy) return;
    busy = true;
    toast('正在停止穿透…');
    wbctl('tunnel-stop').then(function (out) {
      toast(lastLine(out) || '隧道已停止');
    }).catch(function (e) {
      toast('停止失败：' + e.message, true);
    }).then(function () {
      busy = false;
      refreshStatus();
      loadTunnelLog();
    });
  }

  function loadTunnelLog() {
    if (!hasBridge()) { $('tunnel-log').textContent = '请在 KernelSU WebUI 中打开'; return; }
    wbctl('logs tunnel 200').then(function (out) {
      var pre = $('tunnel-log');
      pre.textContent = out || '暂无日志';
      pre.scrollTop = pre.scrollHeight;
    }).catch(function (e) {
      $('tunnel-log').textContent = '读取穿透日志失败：' + e.message;
    });
  }

  function showPage(page) {
    currentPage = page;
    ['home', 'tunnel'].forEach(function (p) {
      var el = $('page-' + p);
      if (el) el.hidden = (p !== page);
    });
    document.querySelectorAll('.nav-btn').forEach(function (btn) {
      var on = btn.getAttribute('data-page') === page;
      btn.classList.toggle('active', on);
      if (on) btn.setAttribute('aria-current', 'page'); else btn.removeAttribute('aria-current');
    });
    if (page === 'tunnel') {
      refreshStatus();
      loadTunnelLog();
    }
    if (window.scrollTo) window.scrollTo(0, 0);
  }

  function parseVersionCode(tag) {
    var m = /^v?(\d+)\.(\d+)\.(\d+)$/.exec(String(tag || ''));
    if (!m) return 0;
    if (Number(m[2]) >= 1000 || Number(m[3]) >= 1000) return 0;
    return Number(m[1]) * 1000000 + Number(m[2]) * 1000 + Number(m[3]);
  }

  function checkUpdate() {
    if (busy) return;
    busy = true;
    var btn = $('btn-check-update');
    btn.disabled = true;
    $('update-hint').textContent = '正在检查 GitHub Release…';
    fetch('https://api.github.com/repos/' + REPO + '/releases/latest', {
      headers: { Accept: 'application/vnd.github+json' }
    }).then(function (res) {
      if (!res.ok) throw new Error('HTTP ' + res.status);
      return res.json();
    }).then(function (rel) {
      var latest = String(rel.tag_name || '');
      $('latest-version').textContent = latest || '—';
      var link = $('release-link');
      if (rel.html_url) {
        link.href = rel.html_url;
        link.hidden = false;
      }
      var latestCode = parseVersionCode(latest);
      var currentCode = state ? Number(state.version_code) : 0;
      if (latestCode && currentCode && latestCode > currentCode) {
        $('update-hint').textContent = '发现新版本，请在 KernelSU 管理器中更新模块；数据会保留。';
      } else if (latestCode && currentCode) {
        $('update-hint').textContent = '已是最新版本。';
      } else {
        $('update-hint').textContent = '已获取最新 Release 信息。';
      }
    }).catch(function (e) {
      $('update-hint').textContent = '检查更新失败：' + e.message + '（可直接打开 Release 页面查看）';
      toast('检查更新失败', true);
    }).then(function () {
      busy = false;
      btn.disabled = false;
    });
  }

  function bind() {
    if (!hasBridge()) $('bridge-warning').hidden = false;

    $('btn-refresh').addEventListener('click', function () { refreshStatus(); });
    document.querySelectorAll('.mini[data-action][data-service]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        doService(btn.getAttribute('data-action'), btn.getAttribute('data-service'));
      });
    });
    $('btn-start-all').addEventListener('click', function () { doService('start', 'all'); });
    $('btn-hot-restart').addEventListener('click', function () { doService('restart', 'all'); });
    $('btn-watcher-start').addEventListener('click', function () {
      if (busy) return;
      busy = true;
      wbctl('watcher-start').then(function () { toast('热停用监听已启动'); })
        .catch(function (e) { toast('启动失败：' + e.message, true); })
        .then(function () { busy = false; refreshStatus(); });
    });
    $('btn-agent-start').addEventListener('click', function () {
      if (busy) return;
      busy = true;
      wbctl('agent-start').then(function () { toast('控制代理已启动'); })
        .catch(function (e) { toast('启动失败：' + e.message, true); })
        .then(function () { busy = false; refreshStatus(); });
    });
    $('btn-stop-all').addEventListener('click', function () { doService('stop', 'all'); });
    $('btn-open-panel').addEventListener('click', openPanel);

    $('autostart').addEventListener('change', function () {
      var input = $('autostart');
      var want = input.checked;
      if (busy) { input.checked = !want; return; }
      busy = true;
      input.disabled = true;
      wbctl('set-autostart ' + (want ? 'on' : 'off')).then(function () {
        toast(want ? '已开启开机自启动' : '已关闭开机自启动');
      }).catch(function (e) {
        input.checked = !want;
        toast('保存失败：' + e.message, true);
      }).then(function () {
        busy = false;
        input.disabled = false;
        refreshStatus();
      });
    });

    $('btn-save-ports').addEventListener('click', savePorts);
    $('btn-toggle-admin').addEventListener('click', toggleAdmin);

    document.querySelectorAll('.tab[data-log]').forEach(function (tab) {
      tab.addEventListener('click', function () {
        logTab = tab.getAttribute('data-log');
        document.querySelectorAll('.tab[data-log]').forEach(function (t) { t.classList.toggle('active', t === tab); });
        loadLog();
      });
    });
    $('btn-log-refresh').addEventListener('click', loadLog);
    $('btn-log-clear').addEventListener('click', function () { $('log-view').textContent = ''; });
    $('btn-check-update').addEventListener('click', checkUpdate);

    document.querySelectorAll('.nav-btn').forEach(function (btn) {
      btn.addEventListener('click', function () { showPage(btn.getAttribute('data-page')); });
    });
    $('btn-tunnel-refresh').addEventListener('click', function () { refreshStatus(); loadTunnelLog(); });
    $('btn-tunnel-stop').addEventListener('click', stopTunnel);
    $('btn-tunnel-quick').addEventListener('click', startQuickTunnel);
    $('btn-tunnel-save').addEventListener('click', function () {
      var f = tunnelForm();
      if (!validateTunnelForm(f)) return;
      saveTunnelSettings(f.token || '-', false);
    });
    $('btn-tunnel-start').addEventListener('click', startNamedTunnel);
    $('btn-tunnel-clear-token').addEventListener('click', function () {
      saveTunnelSettings('CLEAR', false);
    });
    $('btn-toggle-token').addEventListener('click', function () {
      var input = $('tunnel-token');
      var show = input.type === 'password';
      input.type = show ? 'text' : 'password';
      $('btn-toggle-token').textContent = show ? '隐藏' : '显示';
      $('btn-toggle-token').setAttribute('aria-pressed', show ? 'true' : 'false');
    });
    $('tunnel-feature').addEventListener('change', function () {
      saveTunnelSettings('-', true);
    });
    $('tunnel-autostart').addEventListener('change', function () {
      saveTunnelSettings('-', true);
    });
    $('btn-tunnel-log-refresh').addEventListener('click', loadTunnelLog);
    $('btn-copy-tunnel').addEventListener('click', function () {
      var url = $('tunnel-url').textContent;
      if (!url || url === '—') { toast('还没有公网地址', true); return; }
      copyText(url).then(function (ok) {
        toast(ok ? '公网地址已复制' : '复制失败，请长按地址手动复制', !ok);
      });
    });

    refreshStatus().then(function (s) {
      if (s) loadLog();
    });
    setInterval(function () {
      if (!busy && !document.hidden) {
        refreshStatus();
        if (currentPage === 'tunnel') loadTunnelLog();
      }
    }, 15000);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', bind);
  else bind();
})();
