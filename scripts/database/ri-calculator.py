"""
ri-calculator.py
Calculate true break-even for RDS Reserved Instances.
Accounts for upfront cost, hourly rate, and opportunity cost.
"""


def calculate_ri_savings(
    on_demand_hourly: float,
    ri_monthly_hours: float = 730,
    term_months: int = 12,
) -> None:
    scenarios = {
        "No Upfront (1yr)": {"upfront": 0, "hourly": on_demand_hourly * 0.40},
        "Partial Upfront (1yr)": {
            "upfront": on_demand_hourly * 730 * 0.25,
            "hourly": on_demand_hourly * 0.30,
        },
        "All Upfront (1yr)": {"upfront": on_demand_hourly * 730 * 0.55, "hourly": 0},
        "No Upfront (3yr)": {"upfront": 0, "hourly": on_demand_hourly * 0.25},
    }

    on_demand_total = on_demand_hourly * ri_monthly_hours * term_months
    print(f"\nOn-Demand total ({term_months} months): ${on_demand_total:.2f}")
    print(
        f"{'Scenario':<25} {'Upfront':>10} {'Monthly':>10} {'Total':>10} {'Savings':>10} {'%':>6}"
    )
    print("-" * 75)

    for name, opts in scenarios.items():
        if term_months == 36 and "1yr" in name:
            months = 12
        elif term_months == 12 and "3yr" in name:
            months = 36
        else:
            months = term_months

        monthly_cost = opts["hourly"] * ri_monthly_hours
        total = opts["upfront"] + monthly_cost * months
        savings = on_demand_hourly * ri_monthly_hours * months - total
        pct = savings / (on_demand_hourly * ri_monthly_hours * months) * 100

        print(
            f"{name:<25} ${opts['upfront']:>9.2f} ${monthly_cost:>9.2f} "
            f"${total:>9.2f} ${savings:>9.2f} {pct:>5.1f}%"
        )


if __name__ == "__main__":
    import sys

    # Default: db.r6g.large PostgreSQL in us-east-1: $0.192/hour On-Demand
    on_demand = float(sys.argv[1]) if len(sys.argv) > 1 else 0.192
    term = int(sys.argv[2]) if len(sys.argv) > 2 else 12

    print(f"\n{'='*60}")
    print(f"RDS Reserved Instance Calculator")
    print(f"On-Demand hourly rate: ${on_demand:.4f}/hour")
    print(f"Term: {term} months")
    print(f"{'='*60}")

    calculate_ri_savings(on_demand_hourly=on_demand, term_months=term)
