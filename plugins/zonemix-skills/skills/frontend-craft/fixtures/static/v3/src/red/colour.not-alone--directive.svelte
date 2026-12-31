<script>
  let { name, live } = $props();
</script>

<span class="text-xs" class:text-kind-agent={live}>{name}</span>
