# accentRgb: modules.home.stylix.accent as GLSL vec3 components ("r, g, b").
{ accentRgb }:

let
  # Critically-ish damped, a bit softer than the stock stiffness=800/1000.
  # Kept in sync across horizontal-view-movement / window-movement / window-resize
  # so related motion feels like one animation (niri wiki recommendation).
  smoothSpring = "spring damping-ratio=0.9 stiffness=580 epsilon=0.0001";
  overviewSpring = "spring damping-ratio=0.85 stiffness=520 epsilon=0.0001";

  openShader = builtins.toJSON (builtins.readFile ./shaders/window-open.glsl);
  closeShader = builtins.toJSON (
    builtins.replaceStrings [ "@accent@" ] [ accentRgb ] (builtins.readFile ./shaders/window-close.glsl)
  );
in
''
  prefer-no-csd

  // The shaders cost no extra pass: niri renders an opening or closing window
  // offscreen either way, and they add one texture read per pixel.
  animations {
      workspace-switch {
          spring damping-ratio=0.88 stiffness=620 epsilon=0.0001
      }

      // easeOutBack, CSS cubic-bezier(0.34, 1.2, 0.64, 1): a new window grows
      // a hair past its size and settles back, a small pop. window-open.glsl
      // takes the unclamped progress for the scale (opacity stays clamped).
      window-open {
          duration-ms 280
          curve "cubic-bezier" 0.34 1.2 0.64 1.0
          custom-shader ${openShader}
      }

      // Linear: the burn front sweeps the noise at an even pace, and the
      // noise itself is densest mid-range, so it starts and ends softly.
      window-close {
          duration-ms 300
          curve "linear"
          custom-shader ${closeShader}
      }

      horizontal-view-movement {
          ${smoothSpring}
      }

      window-movement {
          ${smoothSpring}
      }

      window-resize {
          ${smoothSpring}
      }

      overview-open-close {
          ${overviewSpring}
      }

      // The Alt-Tab switcher closes on the overview's spring.
      recent-windows-close {
          ${overviewSpring}
      }

      screenshot-ui-open {
          duration-ms 180
          curve "ease-out-expo"
      }

      config-notification-open-close {
          spring damping-ratio=0.8 stiffness=700 epsilon=0.001
      }

      exit-confirmation-open-close {
          spring damping-ratio=0.8 stiffness=450 epsilon=0.01
      }
  }
''
