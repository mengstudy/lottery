"""
数字排列型彩种（福彩3D、排列3、排列5）数据库管理模块
负责 SQLite 数据库的连接、初始化和基本操作
"""
import sqlite3
from pathlib import Path


class DigitDatabaseManager:
    """数字型彩种通用数据库管理类"""

    def __init__(self, code: str, title: str, ball_count: int, db_path: str):
        self.code = code
        self.title = title
        self.ball_count = ball_count
        base_dir = Path(__file__).parent.parent
        self.db_path = base_dir / db_path
        self.conn = None

    def connect(self):
        try:
            self.db_path.parent.mkdir(parents=True, exist_ok=True)
            self.conn = sqlite3.connect(str(self.db_path))
            self.conn.row_factory = sqlite3.Row
            return self.conn
        except sqlite3.Error as e:
            print(f"{self.title}数据库连接错误：{e}")
            raise

    def close(self):
        if self.conn:
            self.conn.close()
            self.conn = None

    def initialize(self):
        try:
            conn = self.connect()
            cursor = conn.cursor()

            red_cols_sql = ", ".join([f"red_{i} INTEGER NOT NULL" for i in range(1, self.ball_count + 1)])
            cursor.execute(f'''
                CREATE TABLE IF NOT EXISTS lottery_results (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    issue TEXT UNIQUE NOT NULL,
                    {red_cols_sql},
                    draw_date DATE NOT NULL,
                    region TEXT
                )
            ''')

            missing_cols_sql = ", ".join([f"num_{i:02d} INTEGER DEFAULT 0" for i in range(0, 10)])
            cursor.execute(f'''
                CREATE TABLE IF NOT EXISTS red_ball_missing (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    issue TEXT UNIQUE NOT NULL,
                    {missing_cols_sql},
                    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                )
            ''')

            cursor.execute(f'CREATE INDEX IF NOT EXISTS idx_{self.code}_issue ON lottery_results(issue)')
            cursor.execute(f'CREATE INDEX IF NOT EXISTS idx_{self.code}_draw_date ON lottery_results(draw_date)')

            conn.commit()
            print(f"{self.title}数据库表初始化成功")

        except sqlite3.Error as e:
            print(f"初始化{self.title}数据库错误：{e}")
            raise
        finally:
            self.close()

    def insert_lottery_result(self, result_data):
        try:
            conn = self.connect()
            cursor = conn.cursor()

            fields = ['issue']
            values = [result_data['issue']]
            placeholders = ['?']

            for i in range(1, self.ball_count + 1):
                fields.append(f'red_{i}')
                values.append(result_data['red_balls'][i - 1])
                placeholders.append('?')

            fields.extend(['draw_date', 'region'])
            values.extend([result_data['draw_date'], result_data.get('region', '')])
            placeholders.extend(['?', '?'])

            sql = f'''
                INSERT OR REPLACE INTO lottery_results
                ({', '.join(fields)})
                VALUES ({', '.join(placeholders)})
            '''

            cursor.execute(sql, values)
            conn.commit()
            return cursor.lastrowid

        except sqlite3.Error as e:
            print(f"插入{self.title}开奖数据错误：{e}")
            raise
        finally:
            self.close()

    def get_latest_issue(self):
        try:
            conn = self.connect()
            cursor = conn.cursor()
            cursor.execute('SELECT issue FROM lottery_results ORDER BY draw_date DESC, issue DESC LIMIT 1')
            result = cursor.fetchone()
            return result['issue'] if result else None
        except sqlite3.Error as e:
            print(f"查询{self.title}最新期号错误：{e}")
            return None
        finally:
            self.close()

    def get_all_results(self, order_by='draw_date'):
        try:
            conn = self.connect()
            cursor = conn.cursor()
            order_clause = f"ORDER BY {order_by} ASC, issue ASC"
            cursor.execute(f'SELECT * FROM lottery_results {order_clause}')
            results = cursor.fetchall()
            return [dict(row) for row in results]
        except sqlite3.Error as e:
            print(f"查询{self.title}所有记录错误：{e}")
            return []
        finally:
            self.close()

    def get_recent_results(self, limit=10):
        try:
            conn = self.connect()
            cursor = conn.cursor()
            cursor.execute('''
                SELECT * FROM lottery_results
                ORDER BY draw_date DESC, issue DESC
                LIMIT ?
            ''', (limit,))
            results = cursor.fetchall()
            return [dict(row) for row in results]
        except sqlite3.Error as e:
            print(f"查询{self.title}最近记录错误：{e}")
            return []
        finally:
            self.close()

    def insert_red_ball_missing(self, issue, missing_data):
        try:
            conn = self.connect()
            cursor = conn.cursor()

            fields = ['issue']
            values = [issue]
            placeholders = ['?']

            for num in range(0, 10):
                field_name = f'num_{num:02d}'
                fields.append(field_name)
                values.append(missing_data.get(num, 0))
                placeholders.append('?')

            sql = f'''
                INSERT OR REPLACE INTO red_ball_missing
                ({', '.join(fields)})
                VALUES ({', '.join(placeholders)})
            '''

            cursor.execute(sql, values)
            conn.commit()
        except sqlite3.Error as e:
            print(f"插入{self.title}遗漏次数错误：{e}")
            raise
        finally:
            self.close()

    def delete_all_red_ball_missing(self):
        try:
            conn = self.connect()
            cursor = conn.cursor()
            cursor.execute('DELETE FROM red_ball_missing')
            conn.commit()
        except sqlite3.Error as e:
            print(f"删除{self.title}遗漏数据错误：{e}")
            raise
        finally:
            self.close()


fc3d_db_manager = DigitDatabaseManager("fc3d", "福彩3D", 3, "data/fc3d_lottery.db")
pl3_db_manager = DigitDatabaseManager("pl3", "排列3", 3, "data/pl3_lottery.db")
pl5_db_manager = DigitDatabaseManager("pl5", "排列5", 5, "data/pl5_lottery.db")
