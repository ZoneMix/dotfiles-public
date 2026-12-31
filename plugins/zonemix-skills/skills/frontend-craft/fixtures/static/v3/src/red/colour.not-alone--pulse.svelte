<script>
  let { busy } = $props();
</script>

<span class="size-2 rounded-full {busy ? 'bg-kind-agent animate-pulse' : 'bg-brand'}"
      title={busy ? 'busy' : 'idle'}></span>
