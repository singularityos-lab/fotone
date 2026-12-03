(function () {
  const ask = navigator.requestMediaKeySystemAccess;
  if (!ask) return;
  navigator.requestMediaKeySystemAccess = function (system, configs) {
    if (system === "com.widevine.alpha") window.webkit.messageHandlers.fotoneWidevine.postMessage(location.hostname);
    return ask.call(navigator, system, configs);
  };
})();
