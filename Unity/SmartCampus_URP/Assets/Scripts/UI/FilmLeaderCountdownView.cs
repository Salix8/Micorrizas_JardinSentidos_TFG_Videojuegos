using TMPro;
using UnityEngine;
using UnityEngine.UI;

/// <summary>
/// Vista visual de la cuenta atrás estilo "film leader" de cine antiguo:
/// una esfera que da una vuelta completa por segundo con el número en el centro,
/// decorada con raíces, hojas y red de micorrizas (shader UI/Deeproot/FilmLeaderCountdown).
///
/// Es puramente local y cosmética: recibe los segundos restantes que ya calcula cada
/// peer (CoopMinigameZoneCountdownTracker) y solo interpola entre llamadas para que el
/// giro sea fluido a 60 fps aunque la lógica se evalúe cada 0,1 s. No toca nada de red.
/// </summary>
[DisallowMultipleComponent]
public sealed class FilmLeaderCountdownView : MonoBehaviour
{
    private static readonly int SweepId = Shader.PropertyToID("_Sweep");
    private static readonly int PulseId = Shader.PropertyToID("_Pulse");
    private static readonly int RevealId = Shader.PropertyToID("_Reveal");

    [Header("References")]
    [SerializeField] private Graphic dialGraphic;
    [SerializeField] private TMP_Text numberLabel;

    [Header("Animation")]
    [SerializeField] [Min(0.01f)] private float revealDuration = 0.35f;
    [SerializeField] [Min(0.1f)] private float pulseDecayPerSecond = 3.5f;
    [SerializeField] private float numberPunchScale = 1.3f;
    [SerializeField] [Min(0.01f)] private float numberPunchDuration = 0.25f;
    [Tooltip("Si no llega ninguna actualización en este tiempo, se deja de extrapolar (evita que corra sola si la lógica se detiene).")]
    [SerializeField] [Min(0.1f)] private float maxExtrapolationSeconds = 0.5f;

    private Material runtimeMaterial;
    private float reportedRemaining;
    private float reportedAt;
    private int shownNumber = -1;
    private float pulse;
    private float punchTimer;
    private float reveal;
    private bool visible;

    public bool HasValidSetup => dialGraphic != null && numberLabel != null;

    private void Awake()
    {
        EnsureMaterial();
    }

    private void OnDisable()
    {
        visible = false;
        reveal = 0f;
        shownNumber = -1;
    }

    private void OnDestroy()
    {
        if (runtimeMaterial != null)
        {
            Destroy(runtimeMaterial);
        }
    }

    /// <summary>Informa de los segundos restantes. Llamar tantas veces como se quiera.</summary>
    public void SetRemaining(float remainingSeconds)
    {
        reportedRemaining = Mathf.Max(0f, remainingSeconds);
        reportedAt = Time.unscaledTime;

        if (!visible)
        {
            visible = true;
            reveal = 0f;
            shownNumber = -1;
        }

        Render();
    }

    private void Update()
    {
        if (!visible)
        {
            return;
        }

        var dt = Time.unscaledDeltaTime;
        reveal = Mathf.MoveTowards(reveal, 1f, dt / revealDuration);
        pulse = Mathf.Max(0f, pulse - dt * pulseDecayPerSecond);
        punchTimer = Mathf.Max(0f, punchTimer - dt);
        Render();
    }

    private void Render()
    {
        EnsureMaterial();

        var sinceReport = Mathf.Min(Time.unscaledTime - reportedAt, maxExtrapolationSeconds);
        var remaining = Mathf.Max(0f, reportedRemaining - sinceReport);

        // Número = segundos enteros que quedan; la esfera recorre la fracción del segundo actual.
        int number;
        float sweep;
        if (remaining <= 0f)
        {
            number = 0;
            sweep = 1f;
        }
        else
        {
            var ceil = Mathf.Ceil(remaining);
            number = (int)ceil;
            sweep = Mathf.Clamp01(ceil - remaining);
        }

        if (number != shownNumber)
        {
            if (shownNumber != -1)
            {
                pulse = 1f;
                punchTimer = numberPunchDuration;
            }

            shownNumber = number;
            if (numberLabel != null)
            {
                numberLabel.text = number > 0 ? number.ToString() : string.Empty;
            }
        }

        if (runtimeMaterial != null)
        {
            runtimeMaterial.SetFloat(SweepId, sweep);
            runtimeMaterial.SetFloat(PulseId, pulse);
            runtimeMaterial.SetFloat(RevealId, EaseOutBack(reveal));
        }

        if (numberLabel != null)
        {
            var punch01 = numberPunchDuration > 0f ? punchTimer / numberPunchDuration : 0f;
            var scale = Mathf.Lerp(1f, numberPunchScale, punch01 * punch01) * Mathf.Clamp01(reveal * 1.5f);
            numberLabel.rectTransform.localScale = new Vector3(scale, scale, 1f);
        }
    }

    private void EnsureMaterial()
    {
        if (runtimeMaterial != null || dialGraphic == null || dialGraphic.material == null)
        {
            return;
        }

        // Instancia propia para no modificar el asset compartido en tiempo de juego.
        runtimeMaterial = new Material(dialGraphic.material) { name = dialGraphic.material.name + " (Runtime)" };
        dialGraphic.material = runtimeMaterial;
    }

    private static float EaseOutBack(float x)
    {
        const float c1 = 1.70158f;
        const float c3 = c1 + 1f;
        x = Mathf.Clamp01(x);
        return 1f + c3 * Mathf.Pow(x - 1f, 3f) + c1 * Mathf.Pow(x - 1f, 2f);
    }
}
