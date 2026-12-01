"""
数字排列型彩种（福彩3D、排列3、排列5）统计计算模块
负责 0~9 遗漏值计算、奇偶比、和值、跨度、冷热号与 0~9+ 遗漏层级分组
"""
from dataclasses import dataclass, field
from typing import Dict, List, Tuple


@dataclass
class DigitMissingStatistics:
    issue: str
    red_missing: Dict[int, int]


@dataclass
class DigitNumberAnalysis:
    issue: str
    draw_date: str
    red_balls: List[int]
    red_odd_even: str
    red_sum: int
    span_value: int
    red_missing_values: List[int]
    max_red_missing: int
    hot_numbers: List[int]
    cold_numbers: List[int]
    missing_groups: Dict[int, List[int]] = field(default_factory=dict)

    def to_dict(self) -> Dict:
        missing_groups_str = {str(k): v for k, v in self.missing_groups.items()}
        return {
            'issue': self.issue,
            'draw_date': self.draw_date,
            'red_balls': self.red_balls,
            'red_odd_even': self.red_odd_even,
            'red_sum': self.red_sum,
            'span_value': self.span_value,
            'red_missing_values': self.red_missing_values,
            'max_red_missing': self.max_red_missing,
            'hot_numbers': self.hot_numbers,
            'cold_numbers': self.cold_numbers,
            'missing_groups': missing_groups_str
        }


class DigitStatsCalculator:
    """数字型彩种统计计算器类"""

    def __init__(self, ball_count: int):
        self.ball_count = ball_count
        self.red_numbers = list(range(0, 10))

    def _extract_balls(self, result: Dict) -> List[int]:
        if 'red_balls' in result and isinstance(result['red_balls'], list):
            return result['red_balls']
        return [result.get(f'red_{i + 1}', 0) for i in range(self.ball_count)]

    def calculate_missing_values(self, lottery_results: List[Dict]) -> List[DigitMissingStatistics]:
        if not lottery_results:
            return []

        red_missing_count = {num: 0 for num in self.red_numbers}
        missing_stats_list = []

        for result in lottery_results:
            current_balls = self._extract_balls(result)
            missing_stats_list.append(
                DigitMissingStatistics(issue=result['issue'], red_missing=red_missing_count.copy())
            )
            drawn_set = set(current_balls)
            for num in self.red_numbers:
                if num in drawn_set:
                    red_missing_count[num] = 0
                else:
                    red_missing_count[num] += 1

        return missing_stats_list

    def get_current_missing_ranking(self, latest_missing: DigitMissingStatistics) -> Dict[str, List[Tuple[int, int]]]:
        ranking = sorted(latest_missing.red_missing.items(), key=lambda x: (-x[1], x[0]))
        return {'red_ranking': ranking}

    def classify_hot_cold_numbers(self, latest_missing: DigitMissingStatistics) -> Tuple[List[int], List[int]]:
        hot_numbers = [num for num, miss in latest_missing.red_missing.items() if miss <= 2]
        cold_numbers = [num for num, miss in latest_missing.red_missing.items() if miss >= 6]
        return sorted(hot_numbers), sorted(cold_numbers)

    def analyze_issue(self, issue_result: Dict, missing_stat: DigitMissingStatistics) -> DigitNumberAnalysis:
        red_balls = self._extract_balls(issue_result)
        odd_count = sum(1 for b in red_balls if b % 2 == 1)
        even_count = len(red_balls) - odd_count
        red_odd_even = f"{odd_count}:{even_count}"
        red_sum = sum(red_balls)
        span_value = max(red_balls) - min(red_balls) if red_balls else 0

        red_missing_values = [missing_stat.red_missing.get(b, 0) for b in red_balls]
        max_red_missing = max(red_missing_values) if red_missing_values else 0

        missing_groups: Dict[int, List[int]] = {}
        for num in self.red_numbers:
            miss = missing_stat.red_missing.get(num, 0)
            bucket = 9 if miss >= 9 else miss
            missing_groups.setdefault(bucket, []).append(num)

        hot_numbers, cold_numbers = self.classify_hot_cold_numbers(missing_stat)

        return DigitNumberAnalysis(
            issue=issue_result['issue'],
            draw_date=str(issue_result.get('draw_date', '')),
            red_balls=red_balls,
            red_odd_even=red_odd_even,
            red_sum=red_sum,
            span_value=span_value,
            red_missing_values=red_missing_values,
            max_red_missing=max_red_missing,
            hot_numbers=hot_numbers,
            cold_numbers=cold_numbers,
            missing_groups=missing_groups
        )

    def calculate_all_missing_for_issue(self, all_results: List[Dict], target_idx: int) -> Tuple[Dict[int, int], Dict]:
        red_missing_count = {num: 0 for num in self.red_numbers}
        for i in range(target_idx):
            drawn_set = set(self._extract_balls(all_results[i]))
            for num in self.red_numbers:
                if num in drawn_set:
                    red_missing_count[num] = 0
                else:
                    red_missing_count[num] += 1
        return red_missing_count, {}


fc3d_calculator = DigitStatsCalculator(3)
pl3_calculator = DigitStatsCalculator(3)
pl5_calculator = DigitStatsCalculator(5)
