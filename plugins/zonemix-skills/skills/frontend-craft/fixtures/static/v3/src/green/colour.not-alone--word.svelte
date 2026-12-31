<script>
  let { endpoint } = $props();
</script>

<span class="inline-flex items-center gap-1">
  <span class="size-2 rounded-full {endpoint.status === 'up' ? 'bg-kind-agent' : 'bg-brand'}"></span>
  {endpoint.status}
</span>
