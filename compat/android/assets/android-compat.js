(() => {
  const device = window.FlowSpaceDevice;
  if (!device) return;

  const pending = new Map();
  let sequence = 0;
  let importedBytes = null;

  function fromBase64(text) {
    const decoded = atob(text);
    return Uint8Array.from(decoded, character => character.charCodeAt(0));
  }

  function stopRequest(id) {
    const request = pending.get(id);
    if (!request) return;
    pending.delete(id);
    request.signal?.removeEventListener('abort', request.abort);
  }

  function fetchGateway(path, options = {}) {
    const id = Date.now().toString(36) + '-' + (++sequence);
    const signal = options.signal;
    return new Promise((resolve, reject) => {
      const request = { resolve, reject, signal, stream: null };
      request.abort = () => {
        const error = new DOMException('已取消请求', 'AbortError');
        if (request.stream) request.stream.error(error);
        else reject(error);
        stopRequest(id);
        device.cancel(id);
      };
      if (signal?.aborted) {
        reject(new DOMException('已取消请求', 'AbortError'));
        return;
      }

      pending.set(id, request);
      signal?.addEventListener('abort', request.abort, { once: true });
      try {
        device.request(id, options.method || 'GET', path, options.body || '');
      } catch (error) {
        stopRequest(id);
        reject(error);
      }
    });
  }

  function receiveGateway([id, phase, status, value]) {
    const request = pending.get(id);
    if (!request) return;
    if (phase === 'headers') {
      const body = status === 204 || status === 205 ? null : new ReadableStream({
        start(controller) {
          request.stream = controller;
        },
        cancel() {
          stopRequest(id);
          device.cancel(id);
        }
      });
      try {
        request.resolve(new Response(body, { status, headers: { 'Content-Type': value } }));
      } catch (error) {
        stopRequest(id);
        device.cancel(id);
        request.reject(error);
      }
    } else if (phase === 'chunk') {
      request.stream?.enqueue(fromBase64(value));
    } else if (phase === 'done') {
      request.stream?.close();
      stopRequest(id);
    } else if (phase === 'error') {
      const error = new Error(value);
      if (request.stream) request.stream.error(error);
      else request.reject(error);
      stopRequest(id);
    }
  }

  async function saveFile(blob, name) {
    const data = new Uint8Array(await blob.arrayBuffer());
    const mime = blob.type.split(';')[0];
    if (!device.beginExport(name, mime, data.length)) {
      throw new Error('无法准备导出，请确认当前没有其他文件操作。');
    }
    try {
      for (let offset = 0; offset < data.length; offset += 32768) {
        const chunk = data.subarray(offset, offset + 32768);
        if (!device.appendExport(btoa(String.fromCharCode(...chunk)))) {
          throw new Error('写入临时导出文件失败。');
        }
      }
      if (!device.finishExport()) throw new Error('无法打开文件保存位置。');
    } catch (error) {
      device.cancelExport();
      throw error;
    }
  }

  function receiveBackup([phase, value]) {
    if (phase === 'start') {
      importedBytes = [];
    } else if (phase === 'error') {
      importedBytes = null;
      window.toast(value);
    } else if (phase === 'chunk' && importedBytes) {
      importedBytes.push(fromBase64(value));
    } else if (phase === 'done' && importedBytes) {
      const file = new Blob(importedBytes, { type: 'application/json' });
      importedBytes = null;
      window.importBackup(file);
    }
  }

  function goBack() {
    if (document.getElementById('dialog').open) {
      window.closeDialog();
      return true;
    }
    if (!document.getElementById('study-overlay').hidden) {
      window.closeStudy();
      return true;
    }
    if (document.getElementById('page-home').hidden) {
      window.switchPage('home');
      return true;
    }
    return false;
  }

  window.FlowSpacePlatform = Object.freeze({
    fetchGateway,
    receiveGateway,
    saveFile,
    receiveBackup,
    goBack,
    gatewayAddress: () => device.gatewayAddress(),
    gatewayChanged: () => window.checkConnection(),
    openBackup: () => device.openBackup(),
    isSystemDark: () => device.isSystemDark(),
    setDark: dark => device.setDark(dark),
    systemAppearanceChanged: () => window.applyTheme()
  });

  document.addEventListener('DOMContentLoaded', () => {
    const address = document.getElementById('backend-location');
    const configure = document.createElement('button');
    configure.type = 'button';
    configure.textContent = '设置网关地址';
    configure.className = 'secondary full';
    configure.style.minHeight = '48px';
    configure.style.marginBottom = '8px';
    configure.addEventListener('click', () => device.configureGateway());
    address.after(configure);

    const notice = document.querySelector('#page-profile .notice');
    notice.textContent = '导图保存在本机。可导出 JSON 备份，或从其他设备恢复。';
  });
})();
