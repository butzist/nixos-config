{...}: {
  # Herdr owns the interactive agent workload: server, terminal panes,
  # OpenCode, rust-analyzer, cargo/rustc, etc. Keeping them in one aggregate
  # slice lets memory pressure be charged to that workload first.
  systemd.user.slices.herdr = {
    Unit.Description = "Herdr workloads";
    Slice = {
      MemoryHigh = "14G";
      MemoryMax = "18G";
      MemorySwapMax = "6G";
      CPUWeight = 50;
      IOWeight = 50;
    };
  };

  # Best-effort desktop reservation. MemoryMin is a hard floor for pages that
  # exist, MemoryLow is the softer reclaim preference. CPUWeight is a relative
  # CPU share, not a hard CPU reservation; lower herdr's weight instead of
  # trying to pin CPUs here.
  systemd.user.slices.desktop = {
    Unit.Description = "Desktop session";
    Slice = {
      MemoryMin = "2G";
      MemoryLow = "4G";
      CPUWeight = 200;
      IOWeight = 200;
    };
  };

  # Move Umbriel out of session.slice into the reserved desktop slice.
  xdg.configFile."systemd/user/umbriel.service.d/10-desktop-slice.conf".text = ''
    [Service]
    Slice=desktop.slice
  '';

  # If you switch back to a Hyprland service unit, keep it in the same slice.
  # The drop-in is harmless when hyprland.service is not present.
  xdg.configFile."systemd/user/hyprland.service.d/10-desktop-slice.conf".text = ''
    [Service]
    Slice=desktop.slice
  '';

  # Browser, shell, and other desktop apps that systemd places in app.slice
  # get the same reclaim preference. Herdr is deliberately not here: the
  # launcher's herdr-service unit puts the server and its panes in herdr.slice
  # instead.
  xdg.configFile."systemd/user/app.slice.d/10-desktop.conf".text = ''
    [Slice]
    MemoryLow=4G
    CPUWeight=200
    IOWeight=200
  '';
}
