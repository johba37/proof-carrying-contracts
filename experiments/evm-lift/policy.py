"""Wallet decision. The installed policy selects the rule independently of the proof."""
from distribution import predicate

PROPERTY = "bafyreift4fcqmmqzqse44ajfz3c7tzvxnnysfure6c3bjbyzmhnpnigzpm"


def evaluate(packet, pin, runtime, observations):
    return predicate.evaluate(packet, pin, runtime, observations, property_id=PROPERTY)
