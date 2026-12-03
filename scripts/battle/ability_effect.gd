class_name AbilityEffect
extends Resource

# Abstract base for ability effects. Every effect is data or a pure calculator:
# it says *what* an action would do and never mutates a combatant.
# ActionResolver is the only code that applies effects.
