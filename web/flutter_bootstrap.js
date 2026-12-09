{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    suppressMultithreadingWarning: true
  },
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}}
  }
});
