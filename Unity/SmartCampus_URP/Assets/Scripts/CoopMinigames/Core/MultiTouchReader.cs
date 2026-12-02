using System.Collections.Generic;
using UnityEngine;
#if ENABLE_INPUT_SYSTEM
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.EnhancedTouch;
#endif

namespace SmartCampus.Coop.Minigames
{
    /// <summary>
    /// Lee los dedos que estan tocando la pantalla desde tres fuentes (EnhancedTouch, el dispositivo
    /// Touchscreen del Input System y el Input clasico) y usa la que vea mas dedos. Asi el pellizco
    /// no depende de una sola via, y el diagnostico en pantalla muestra que ve cada una en el movil.
    /// </summary>
    public static class MultiTouchReader
    {
        public readonly struct TouchSample
        {
            public TouchSample(int id, Vector2 position)
            {
                Id = id;
                Position = position;
            }

            public int Id { get; }
            public Vector2 Position { get; }
        }

        private static readonly List<TouchSample> enhancedBuffer = new();
        private static readonly List<TouchSample> deviceBuffer = new();
        private static readonly List<TouchSample> legacyBuffer = new();
        private static readonly List<TouchSample> lastResult = new();

        public static int EnhancedCount { get; private set; }
        public static int DeviceCount { get; private set; }
        public static int LegacyCount { get; private set; }
        public static bool EnhancedEnabled { get; private set; }
        public static string LastSource { get; private set; } = "-";

        /// <summary>Rellena <paramref name="output"/> con los dedos activos.</summary>
        public static int Read(List<TouchSample> output)
        {
            Refresh();
            output.Clear();
            output.AddRange(lastResult);
            return output.Count;
        }

        public static string Describe()
        {
            return $"Toques: enhanced {EnhancedCount}{(EnhancedEnabled ? string.Empty : " (desactivado)")} / touchscreen {DeviceCount} / clasico {LegacyCount} -> {LastSource}";
        }

        private static void Refresh()
        {
            enhancedBuffer.Clear();
            deviceBuffer.Clear();
            legacyBuffer.Clear();
            EnhancedEnabled = false;

#if ENABLE_INPUT_SYSTEM
            EnhancedEnabled = EnhancedTouchSupport.enabled;
            if (EnhancedEnabled)
            {
                var touches = UnityEngine.InputSystem.EnhancedTouch.Touch.activeTouches;
                for (var index = 0; index < touches.Count; index++)
                {
                    var touch = touches[index];
                    if (touch.phase == UnityEngine.InputSystem.TouchPhase.Ended || touch.phase == UnityEngine.InputSystem.TouchPhase.Canceled)
                    {
                        continue;
                    }

                    enhancedBuffer.Add(new TouchSample(touch.touchId, touch.screenPosition));
                }
            }

            var touchscreen = Touchscreen.current;
            if (touchscreen != null)
            {
                var controls = touchscreen.touches;
                for (var index = 0; index < controls.Count; index++)
                {
                    var control = controls[index];
                    if (!control.isInProgress)
                    {
                        continue;
                    }

                    deviceBuffer.Add(new TouchSample(control.touchId.ReadValue(), control.position.ReadValue()));
                }
            }
#endif

#if ENABLE_LEGACY_INPUT_MANAGER
            var legacyCount = UnityEngine.Input.touchCount;
            for (var index = 0; index < legacyCount; index++)
            {
                var touch = UnityEngine.Input.GetTouch(index);
                if (touch.phase == UnityEngine.TouchPhase.Ended || touch.phase == UnityEngine.TouchPhase.Canceled)
                {
                    continue;
                }

                legacyBuffer.Add(new TouchSample(touch.fingerId, touch.position));
            }
#endif

            EnhancedCount = enhancedBuffer.Count;
            DeviceCount = deviceBuffer.Count;
            LegacyCount = legacyBuffer.Count;

            lastResult.Clear();
            if (EnhancedCount >= DeviceCount && EnhancedCount >= LegacyCount && EnhancedCount > 0)
            {
                LastSource = "enhanced";
                lastResult.AddRange(enhancedBuffer);
            }
            else if (DeviceCount >= LegacyCount && DeviceCount > 0)
            {
                LastSource = "touchscreen";
                lastResult.AddRange(deviceBuffer);
            }
            else if (LegacyCount > 0)
            {
                LastSource = "clasico";
                lastResult.AddRange(legacyBuffer);
            }
            else
            {
                LastSource = "-";
            }

            // Orden estable por id para que el par de dedos no cambie entre frames.
            lastResult.Sort((left, right) => left.Id.CompareTo(right.Id));
        }
    }
}
