<script lang="ts">
  let { level }: { level: string } = $props();

  const tone = 'var(--severity-critical)'; // red
</script>

<span style:color={tone}>{level}</span>
