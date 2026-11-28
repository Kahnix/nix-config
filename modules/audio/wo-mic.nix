{
  unfreePackages = [ "wo-mic" ];

  # Phone as a microphone: `wo-mic PHONE_IP` plays into an ALSA loopback, and a
  # PipeWire source named WO-Mic reads the other end.
  flake.modules.nixos.wo-mic =
    { pkgs, ... }:
    {
      boot.kernelModules = [ "snd-aloop" ];
      # One substream per loopback PCM (default 8). Java Sound picks Clips and
      # SourceDataLines from the first mixer that can open several lines at once,
      # and an 8-substream loopback is the only such device here, so every Java
      # game (RuneLite) played into it instead of PipeWire's `default`. That
      # also locked the capture side to the game's format (22050 Hz stereo), so
      # the WO-Mic source failed to open and pavucontrol aborted.
      # With one substream nothing qualifies and Java falls back to the first
      # playback device, `default`. WO Mic only uses substream 0.
      boot.extraModprobeConfig = "options snd-aloop pcm_substreams=1";
      environment.systemPackages = [ pkgs.wo-mic ];

      # WO Mic outputs 48 kHz, 16-bit mono PCM to the ALSA loopback device.
      # Keeping PipeWire at 48 kHz avoids an unnecessary resampling step.
      services.pipewire = {
        wireplumber.extraConfig."51-wo-mic-loopback" = {
          "monitor.alsa.rules" = [
            {
              matches = [
                { "device.name" = "alsa_card.platform-snd_aloop.0"; }
              ];
              actions."update-props"."device.disabled" = true;
            }
          ];
        };
        extraConfig = {
          pipewire."10-clock-rate"."context.properties" = {
            "default.clock.rate" = 48000;
            "default.clock.allowed-rates" = [ 48000 ];
          };
          # channel_map=mono: without it the node keeps a stereo volume while
          # pulse reports a mono map, and pavucontrol aborts on the mismatch.
          pipewire-pulse."50-wo-mic-audio"."pulse.cmd" = [
            {
              cmd = "load-module";
              args = "module-alsa-source source_name=wo_mic source_properties=device.description=WO-Mic channels=1 channel_map=mono rate=48000 format=s16le device=hw:Loopback,1,0 fragments=8 fragment_size=1920";
              flags = [ "nofail" ];
            }
          ];
        };
      };
    };
}
