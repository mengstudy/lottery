"""
数字排列型彩种（福彩3D、排列3、排列5）爬虫模块
分别对接福彩中心接口与体彩中心接口，抓取并解析开奖结果
"""
import requests
import time
import logging
import re
from datetime import datetime
from typing import List, Dict, Optional
from pathlib import Path

from database.digit_db_manager import fc3d_db_manager, pl3_db_manager, pl5_db_manager

logger = logging.getLogger(__name__)
if not logger.handlers:
    logging.basicConfig(
        level=logging.INFO,
        format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
        handlers=[
            logging.FileHandler(Path(__file__).parent.parent / 'crawler.log'),
            logging.StreamHandler()
        ]
    )

CWL_API_URL = "https://www.cwl.gov.cn/cwl_admin/front/cwlkj/search/kjxx/findDrawNotice"
SPORTTERY_API_URL = "https://webapi.sporttery.cn/gateway/lottery/getHistoryPageListV1.qry"
REQUEST_DELAY = 1.5
TIMEOUT = 12
MAX_RETRIES = 3
RETRY_DELAY = 2.5


class DigitLotteryCrawler:
    """数字型彩种通用爬虫类"""

    def __init__(self, code: str, title: str, ball_count: int, source_type: str, source_code: str, db_manager):
        self.code = code
        self.title = title
        self.ball_count = ball_count
        self.source_type = source_type  # 'cwl' 或 'sporttery'
        self.source_code = source_code  # '3d' 或 '35' / '350133'
        self.db_manager = db_manager
        self.session = requests.Session()
        if source_type == 'cwl':
            self.session.headers.update({
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/121.0.0.0 Safari/537.36',
                'Accept': 'application/json, text/javascript, */*; q=0.01',
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
                'Referer': 'https://www.cwl.gov.cn/ygkj/wqkjgg/',
                'X-Requested-With': 'XMLHttpRequest'
            })
        else:
            self.session.headers.update({
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/121.0.0.0 Safari/537.36',
                'Accept': 'application/json, text/plain, */*',
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
                'Referer': 'https://www.lottery.gov.cn/',
                'Origin': 'https://www.lottery.gov.cn'
            })

    def _fetch_json(self, url: str, params: dict = None, retry_count: int = 0) -> Optional[dict]:
        try:
            response = self.session.get(url, params=params, timeout=TIMEOUT)
            response.raise_for_status()
            time.sleep(REQUEST_DELAY)
            return response.json()
        except requests.exceptions.RequestException as e:
            logger.error(f"{self.title} API 请求失败：{e}")
            if retry_count < MAX_RETRIES:
                time.sleep(RETRY_DELAY)
                return self._fetch_json(url, params, retry_count + 1)
            return None
        except Exception as e:
            logger.error(f"{self.title} JSON 解析失败：{e}")
            return None

    def _parse_date(self, date_str: str) -> Optional[datetime]:
        for fmt in ('%Y-%m-%d', '%Y/%m/%d', '%Y年%m月%d日'):
            try:
                return datetime.strptime(date_str, fmt)
            except ValueError:
                continue
        match = re.search(r'(\d{4})[-./](\d{1,2})[-./](\d{1,2})', date_str)
        if match:
            year, month, day = map(int, match.groups())
            return datetime(year, month, day)
        return None

    def _parse_api_response(self, json_data: dict) -> List[Dict]:
        results = []
        if not json_data:
            return results

        if self.source_type == 'cwl':
            items = json_data.get('result', [])
            for item in items:
                try:
                    issue = str(item.get('code', '')).strip()
                    if not issue or not re.match(r'^\d+$', issue):
                        continue
                    red_str = item.get('red', '')
                    balls = [int(x.strip()) for x in red_str.split(',') if x.strip()]
                    if len(balls) != self.ball_count:
                        continue
                    date_clean = str(item.get('date', '')).split('(')[0].strip()
                    draw_date = self._parse_date(date_clean)
                    if not draw_date:
                        continue
                    results.append({
                        'issue': issue,
                        'red_balls': balls,
                        'draw_date': draw_date.strftime('%Y-%m-%d'),
                        'region': item.get('content', '')
                    })
                except (ValueError, KeyError, TypeError):
                    continue
        else:
            items = json_data.get('value', {}).get('list', [])
            for item in items:
                try:
                    issue = str(item.get('lotteryDrawNum', '')).strip()
                    if not issue or not re.match(r'^\d+$', issue):
                        continue
                    res_str = str(item.get('lotteryDrawResult', '')).strip()
                    balls = [int(x.strip()) for x in res_str.split() if x.strip()]
                    if len(balls) != self.ball_count:
                        continue
                    draw_date = self._parse_date(str(item.get('lotteryDrawTime', '')).strip())
                    if not draw_date:
                        continue
                    results.append({
                        'issue': issue,
                        'red_balls': balls,
                        'draw_date': draw_date.strftime('%Y-%m-%d'),
                        'region': item.get('poolBalanceAfterdraw', '') or ''
                    })
                except (ValueError, KeyError, TypeError):
                    continue

        return results

    def validate_result(self, result: Dict) -> bool:
        if not result or not result.get('issue') or not result.get('draw_date'):
            return False
        balls = result.get('red_balls', [])
        if len(balls) != self.ball_count:
            return False
        return all(isinstance(b, int) and 0 <= b <= 9 for b in balls)

    def _build_params(self, page_no: int, page_size: int) -> dict:
        if self.source_type == 'cwl':
            return {
                'name': self.source_code,
                'issueCount': '',
                'issueStart': '',
                'issueEnd': '',
                'dayStart': '',
                'dayEnd': '',
                'pageNo': page_no,
                'pageSize': page_size,
                'week': '',
                'systemType': 'PC'
            }
        return {
            'gameNo': self.source_code,
            'provinceId': 0,
            'pageSize': page_size,
            'isVerify': 1,
            'pageNo': page_no
        }

    def fetch_latest_data(self, page_size: int = 30) -> List[Dict]:
        url = CWL_API_URL if self.source_type == 'cwl' else SPORTTERY_API_URL
        json_data = self._fetch_json(url, self._build_params(1, page_size))
        return self._parse_api_response(json_data)

    def fetch_all_history(self, max_pages: int = 80, page_size: int = 100) -> List[Dict]:
        url = CWL_API_URL if self.source_type == 'cwl' else SPORTTERY_API_URL
        all_results = []
        for page in range(1, max_pages + 1):
            json_data = self._fetch_json(url, self._build_params(page, page_size))
            page_results = self._parse_api_response(json_data)
            if not page_results:
                break
            for item in page_results:
                if self.validate_result(item):
                    self.db_manager.insert_lottery_result(item)
                    all_results.append(item)
            if len(page_results) < page_size:
                break
        return all_results


fc3d_crawler = DigitLotteryCrawler("fc3d", "福彩3D", 3, "cwl", "3d", fc3d_db_manager)
pl3_crawler = DigitLotteryCrawler("pl3", "排列3", 3, "sporttery", "35", pl3_db_manager)
pl5_crawler = DigitLotteryCrawler("pl5", "排列5", 5, "sporttery", "350133", pl5_db_manager)
