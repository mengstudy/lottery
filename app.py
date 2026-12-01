"""
Flask 应用主入口
提供 Web 界面和 API 接口
"""
import json
from flask import Flask, render_template, jsonify, request, Response, stream_with_context
from pathlib import Path
import sys

# 添加项目路径
sys.path.insert(0, str(Path(__file__).parent))

from database.db_manager import db_manager
from analyzer.stats_calculator import calculator
from crawler.crawler import crawler
from database.dlt_db_manager import dlt_db_manager
from analyzer.dlt_stats_calculator import dlt_calculator
from crawler.dlt_crawler import dlt_crawler
from database.kl8_db_manager import kl8_db_manager
from analyzer.kl8_stats_calculator import kl8_calculator
from crawler.kl8_crawler import kl8_crawler
from database.digit_db_manager import fc3d_db_manager, pl3_db_manager, pl5_db_manager
from analyzer.digit_stats_calculator import fc3d_calculator, pl3_calculator, pl5_calculator
from crawler.digit_crawler import fc3d_crawler, pl3_crawler, pl5_crawler
from functools import wraps
from analyzer.video_searcher import search_aggregate, decrypt_tvbox_config, search_stream_generator



# 操作口令（统一配置）
OPERATION_PASSWORD = 'ssq2026'


def require_password(f):
    """装饰器：验证操作口令"""
    @wraps(f)
    def decorated_function(*args, **kwargs):
        data = request.get_json()
        password = data.get('password', '') if data else ''
        
        if password != OPERATION_PASSWORD:
            return jsonify({'success': False, 'message': '口令错误！'})
        
        return f(*args, **kwargs)
    return decorated_function


app = Flask(__name__)
app.config['JSON_AS_ASCII'] = False  # 支持中文


@app.route('/')
def index():
    """首页 - 游戏大厅"""
    return render_template('game_lobby.html')


@app.route('/contra.html')
def contra_game():
    """魂斗罗"""
    return render_template('contra.html')


@app.route('/mario.html')
def mario_game():
    """超级玛丽"""
    return render_template('mario.html')


@app.route('/mount_and_blade_3d.html')
def mount_and_blade_3d_game():
    """骑马与砍杀3D"""
    return render_template('mount_and_blade_3d.html')


@app.route('/racing.html')
def racing_game():
    """极速狂飙"""
    return render_template('racing.html')


@app.route('/tank_battle.html')
def tank_battle_game():
    """经典坦克大战"""
    return render_template('tank_battle.html')


@app.route('/pvz.html')
def pvz_game():
    """植物大战僵尸"""
    return render_template('pvz.html')


@app.route('/cs.html')
def cs_game():
    """CS枪战"""
    return render_template('cs.html')


@app.route('/ssq')
def ssq_index():
    """双色球首页 - 最新数据看板"""
    try:
        # 获取最新一期数据
        latest_results = db_manager.get_recent_results(1)
        
        if not latest_results:
            return render_template('index.html', 
                                 error="暂无数据，请先更新数据")
        
        latest = latest_results[0]
        
        # 获取所有历史数据用于计算遗漏值
        all_results = db_manager.get_all_results(order_by='draw_date')
        
        # 转换数据格式
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5'], result['red_6']],
                'blue_ball': result.get('blue', 0),  # 使用 get 避免 KeyError
                'draw_date': str(result['draw_date'])
            })
        
        # 计算遗漏值
        missing_stats = calculator.calculate_missing_values(formatted_results)
        
        if missing_stats:
            latest_missing = missing_stats[-1]
            
            # 获取遗漏排行榜
            ranking = calculator.get_current_missing_ranking(latest_missing)
            
            # 分类冷热号
            hot_numbers, cold_numbers = calculator.classify_hot_cold_numbers(latest_missing)
            
            # 分析最新一期
            analysis = calculator.analyze_issue(latest, latest_missing)
            
            return render_template('index.html',
                                 latest=latest,
                                 analysis=analysis.to_dict(),
                                 red_ranking=ranking['red_ranking'],
                                 blue_ranking=ranking['blue_ranking'],
                                 hot_numbers=hot_numbers,
                                 cold_numbers=cold_numbers)
        else:
            return render_template('index.html', latest=latest, error="无法计算遗漏值")
            
    except Exception as e:
        return render_template('index.html', 
                             error=f"加载数据失败：{str(e)}",
                             latest=None)


@app.route('/ssq/history')
def ssq_history():
    """双色球历史数据列表页面"""
    try:
        page = request.args.get('page', 1, type=int)
        per_page = 20
        
        # 获取所有数据（按 draw_date 升序排列）
        all_results = db_manager.get_all_results(order_by='draw_date')
        
        # 转换为字典列表
        results_list = []
        for result in all_results:
            results_list.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5'], result['red_6']],
                'blue_ball': result.get('blue', 0),  # 使用 get 避免 KeyError
                'draw_date': str(result['draw_date']),
                'region': result.get('region', '')  # 中奖地区
            })
        
        # 计算遗漏值（需要升序排列）
        if results_list:
            # 复制一份用于计算遗漏值（保持升序）
            results_for_calc = results_list.copy()
            missing_stats = calculator.calculate_missing_values(results_for_calc)
                    
            # 倒序排列用于显示（最新的在前）
            results_list.reverse()
                
        # 分页
        total = len(results_list)
        start_idx = (page - 1) * per_page
        end_idx = start_idx + per_page
        paginated_results = results_list[start_idx:end_idx]
                
        # 为当前页的数据添加分析信息
        if results_list and missing_stats:
            # 找到当前页数据在倒序列表中的起始位置对应的正序索引
            for i, result in enumerate(paginated_results):
                # 在倒序列表中的索引
                reverse_idx = start_idx + i
                # 对应的正序索引（从后往前）
                forward_idx = len(results_list) -1 - reverse_idx
                        
                if 0 <= forward_idx < len(missing_stats):
                    analysis = calculator.analyze_issue(result, missing_stats[forward_idx])
                    result['odd_even'] = analysis.red_odd_even
                    result['max_red_missing'] = analysis.max_red_missing
                    result['blue_missing'] = analysis.blue_missing_value
                    # 添加红色中奖号码的遗漏次数列表
                    result['red_balls_missing'] = analysis.red_missing_values
        else:
            for result in paginated_results:
                result['odd_even'] = '-'
                result['max_red_missing'] = 0
                result['blue_missing'] = 0
        
        total_pages = (total + per_page - 1) // per_page
        
        # 计算显示的页码范围（最多显示 10 个页码）
        page_range = 10
        start_page = max(1, page - page_range // 2)
        end_page = min(total_pages, start_page + page_range - 1)
        
        # 调整起始页，确保始终显示 page_range 个页码
        if end_page - start_page + 1 < page_range:
            start_page = max(1, end_page - page_range + 1)
        
        return render_template('history.html',
                             results=paginated_results,
                             current_page=page,
                             total_pages=total_pages,
                             start_page=start_page,
                             end_page=end_page,
                             total=total)
                              
    except Exception as e:
        # 发生异常时也要传递必要的变量
        return render_template('history.html', 
                             error=f"加载历史数据失败：{str(e)}",
                             results=[],
                             current_page=page,
                             total_pages=0,
                             start_page=1,
                             end_page=0,
                             total=0)


@app.route('/ssq/missing_groups')
def ssq_missing_groups():
    """双色球历史遗漏分组页面 - 显示每期的遗漏次数分组"""
    try:
        # 获取页码参数
        page = request.args.get('page', 1, type=int)
        per_page = 10  # 每页显示 10 期
        
        # 获取所有历史数据
        all_results = db_manager.get_all_results(order_by='draw_date')
        
        if not all_results:
            return render_template('missing_groups.html', 
                                 error="暂无数据，请先更新数据")
        
        # 转换数据格式
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5'], result['red_6']],
                'blue_ball': result.get('blue', 0),
                'draw_date': str(result['draw_date'])
            })
        
        # 计算遗漏值
        missing_stats = calculator.calculate_missing_values(formatted_results)
        
        # 为每期计算遗漏分组
        issues_with_groups = []
        for i, stat in enumerate(missing_stats):
            # 计算该期的遗漏分组
            missing_groups = calculator.calculate_all_red_missing_groups(stat)
            
            # 获取对应的开奖信息
            result = formatted_results[i] if i < len(formatted_results) else None
            
            if result:
                # 构建红球遗漏详情列表
                red_missing_details = []
                for j, red_ball in enumerate(result['red_balls']):
                    # 从 stat.red_missing 字典中获取该号码的遗漏值
                    missing_val = stat.red_missing.get(red_ball, 0)
                    red_missing_details.append({
                        'ball': red_ball,
                        'missing': missing_val
                    })
                
                # 按遗漏次数从小到大排序
                red_missing_details.sort(key=lambda x: x['missing'])
                
                issues_with_groups.append({
                    'issue': result['issue'],
                    'draw_date': result['draw_date'],
                    'red_balls': result['red_balls'],
                    'blue_ball': result['blue_ball'],
                    'missing_groups': {str(k): v for k, v in missing_groups.items()},
                    'red_missing_details': red_missing_details  # 添加红球遗漏详情
                })
        
        # 倒序排列（最新的在前）
        issues_with_groups.reverse()
        
        # 分页
        total = len(issues_with_groups)
        total_pages = (total + per_page - 1) // per_page
        
        # 确保页码在有效范围内
        if page < 1:
            page = 1
        elif page > total_pages:
            page = total_pages
        
        start_idx = (page - 1) * per_page
        end_idx = start_idx + per_page
        paginated_issues = issues_with_groups[start_idx:end_idx]
        
        # 计算分页导航
        start_page = max(1, page - 2)
        end_page = min(total_pages, page + 2)
        
        return render_template('missing_groups.html',
                             issues=paginated_issues,
                             current_page=page,
                             total_pages=total_pages,
                             start_page=start_page,
                             end_page=end_page,
                             total_count=total)
    except Exception as e:
        return render_template('missing_groups.html', 
                             error=f"加载数据失败：{str(e)}")


@app.route('/ssq/analysis/<issue>')
def ssq_analysis(issue):
    """双色球单期详情分析页面"""
    try:
        # 获取该期数据
        all_results = db_manager.get_all_results(order_by='draw_date')
        
        target_result = None
        for result in all_results:
            if result['issue'] == issue:
                target_result = result
                break
        
        if not target_result:
            return render_template('analysis.html', error=f"未找到期号 {issue} 的数据")
        
        # 格式化数据
        formatted_result = {
            'issue': target_result['issue'],
            'red_balls': [target_result['red_1'], target_result['red_2'], 
                         target_result['red_3'], target_result['red_4'],
                         target_result['red_5'], target_result['red_6']],
            'blue_ball': target_result.get('blue', 0),  # 使用 get 避免 KeyError
            'draw_date': str(target_result['draw_date'])
        }
        
        # 计算遗漏值
        missing_stats = calculator.calculate_missing_values(all_results)
        
        # 找到对应的遗漏统计
        target_missing = None
        for stat in missing_stats:
            if stat.issue == issue:
                target_missing = stat
                break
        
        if target_missing:
            analysis_result = calculator.analyze_issue(formatted_result, target_missing)
            
            # 查找上一期数据
            prev_issue_data = None
            prev_analysis = None
            
            # 找到当前期在列表中的位置
            for i, result in enumerate(all_results):
                if result['issue'] == issue and i > 0:
                    # 获取上一期数据
                    prev_result = all_results[i - 1]
                    prev_issue_data = {
                        'issue': prev_result['issue'],
                        'red_balls': [prev_result['red_1'], prev_result['red_2'],
                                     prev_result['red_3'], prev_result['red_4'],
                                     prev_result['red_5'], prev_result['red_6']],
                        'blue_ball': prev_result.get('blue', 0),
                        'draw_date': str(prev_result['draw_date'])
                    }
                    
                    # 获取上一期的遗漏统计
                    for stat in missing_stats:
                        if stat.issue == prev_result['issue']:
                            # 计算上一期的遗漏分组
                            prev_missing_groups = calculator.calculate_all_red_missing_groups(stat)
                            # 将键转换为字符串，方便模板访问
                            prev_analysis = {
                                'missing_groups': {str(k): v for k, v in prev_missing_groups.items()}
                            }
                            break
                    break
            
            # 查找下一期数据
            next_issue_data = None
            next_analysis = None
            
            # 找到当前期在列表中的位置
            for i, result in enumerate(all_results):
                if result['issue'] == issue and i < len(all_results) - 1:
                    # 获取下一期数据（注意：all_results 是按开奖日期倒序排列的，所以下一期是 i+1）
                    next_result = all_results[i + 1]
                    next_issue_data = {
                        'issue': next_result['issue'],
                        'red_balls': [next_result['red_1'], next_result['red_2'],
                                     next_result['red_3'], next_result['red_4'],
                                     next_result['red_5'], next_result['red_6']],
                        'blue_ball': next_result.get('blue', 0),
                        'draw_date': str(next_result['draw_date'])
                    }
                    
                    # 获取下一期的遗漏统计
                    for stat in missing_stats:
                        if stat.issue == next_result['issue']:
                            # 计算下一期的遗漏分组
                            next_missing_groups = calculator.calculate_all_red_missing_groups(stat)
                            # 将键转换为字符串，方便模板访问
                            next_analysis = {
                                'missing_groups': {str(k): v for k, v in next_missing_groups.items()}
                            }
                            break
                    break
            
            # 如果没有下一期数据，模拟下期未开奖的情况（所有红球遗漏次数 +1，但本期开出号码遗漏为 0）
            if not next_analysis:
                # 构建模拟的遗漏分组
                # 规则：本期开出的 6 个红球遗漏值 = 0，其他红球遗漏值 = 当前遗漏值 + 1
                simulated_groups = {}
                
                # 获取本期开出的红球号码
                current_drawn_red_balls = set(analysis_result.red_balls)
                
                for red_num in range(1, 34):
                    if red_num in current_drawn_red_balls:
                        # 本期开出的号码，遗漏值为 0
                        missing_val = 0
                    else:
                        # 未开出的号码，遗漏值 +1
                        missing_val = target_missing.red_missing.get(red_num, 0) + 1
                    
                    # 将遗漏值≥9 的都归为"9"这一组
                    group_key = 9 if missing_val >= 9 else missing_val
                    
                    if group_key not in simulated_groups:
                        simulated_groups[group_key] = []
                    simulated_groups[group_key].append(red_num)
                
                next_analysis = {
                    'missing_groups': {str(k): v for k, v in simulated_groups.items()},
                    'no_next_draw': True  # 标记没有下一期开奖数据
                }
            
            # 构建号码遗漏详情
            number_details = []
            for i, red_ball in enumerate(formatted_result['red_balls']):
                number_details.append({
                    'type': '红球',
                    'number': red_ball,
                    'missing': analysis_result.red_missing_values[i]
                })
            
            number_details.append({
                'type': '蓝球',
                'number': formatted_result['blue_ball'],
                'missing': analysis_result.blue_missing_value
            })
            
            return render_template('analysis.html',
                                 issue_data=formatted_result,
                                 analysis=analysis_result.to_dict(),
                                 number_details=number_details,
                                 prev_issue_data=prev_issue_data,
                                 prev_analysis=prev_analysis,
                                 next_issue_data=next_issue_data,
                                 next_analysis=next_analysis)
        else:
            return render_template('analysis.html', 
                                 issue_data=formatted_result,
                                 error="无法计算遗漏值")
                                  
    except Exception as e:
        return render_template('analysis.html', 
                             error=f"加载分析数据失败：{str(e)}",
                             issue_data=None)


@app.route('/ssq/api/update_data', methods=['POST'])
@require_password
def ssq_update_data():
    """API: 手动触发双色球数据更新"""
    try:
        # 抓取最新数据
        new_results = crawler.fetch_latest_data()
        
        if not new_results:
            return jsonify({'success': False, 'message': '抓取数据失败'})
        
        # 插入数据库
        inserted_count = 0
        for result in new_results:
            # 验证数据
            if crawler.validate_result(result):
                db_manager.insert_lottery_result(result)
                inserted_count += 1
        
        return jsonify({
            'success': True,
            'message': f'成功更新 {inserted_count} 条数据',
            'count': inserted_count
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'message': f'更新失败：{str(e)}'
        })


@app.route('/ssq/api/update_all_history', methods=['POST'])
@require_password
def ssq_update_all_history():
    """API: 更新双色球所有历史数据"""
    try:
        # 使用爬虫抓取所有历史数据
        all_results = crawler.fetch_all_history_by_api(max_pages=100)  # 最多抓取 100 页（3000 期）
        
        if not all_results:
            return jsonify({'success': False, 'message': '抓取历史数据失败'})
        
        # 插入数据库
        inserted_count = 0
        for result in all_results:
            # 验证数据
            if crawler.validate_result(result):
                db_manager.insert_lottery_result(result)
                inserted_count += 1
        
        return jsonify({
            'success': True,
            'message': f'成功更新 {inserted_count} 条历史数据',
            'count': inserted_count,
            'total': len(all_results)
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'message': f'更新失败：{str(e)}'
        })


@app.route('/ssq/api/missing_trend/<int:number>')
def ssq_missing_trend(number):
    """API: 获取双色球指定号码的遗漏走势"""
    try:
        is_blue = request.args.get('is_blue', 'false').lower() == 'true'
        
        all_results = db_manager.get_all_results(order_by='draw_date')
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5'], result['red_6']],
                'blue_ball': result['blue'],
                'draw_date': str(result['draw_date'])
            })
        
        missing_stats = calculator.calculate_missing_values(formatted_results)
        
        # 获取遗漏趋势
        trend = calculator.get_missing_trend(number, missing_stats, is_blue)
        
        # 构建返回数据
        chart_data = {
            'labels': [stat.issue for stat in missing_stats],
            'values': trend
        }
        
        return jsonify(chart_data)
        
    except Exception as e:
        return jsonify({'error': str(e)}), 500


@app.route('/ssq/api/statistics')
def ssq_statistics():
    """API: 获取双色球统计信息"""
    try:
        all_results = db_manager.get_all_results(order_by='draw_date')
        
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5'], result['red_6']],
                'blue_ball': result['blue'],
                'draw_date': str(result['draw_date'])
            })
        
        # 计算频率
        frequency = calculator.get_number_frequency(formatted_results)
        
        return jsonify(frequency)
        
    except Exception as e:
        return jsonify({'error': str(e)}), 500


@app.route('/ssq/api/calculate_missing_tables', methods=['POST'])
@require_password
def ssq_calculate_missing_tables():
    """API: 一键计算双色球遗漏次数表"""
    try:
        import time
        start_time = time.time()
        
        # 获取所有开奖数据（升序）
        all_results = db_manager.get_all_results(order_by='draw_date')
        
        if not all_results:
           return jsonify({'error': '没有开奖数据'}), 400
        
        total_count = len(all_results)
        processed_count = 0
        
        # 清空旧的遗漏次数表
        db_manager.delete_all_red_ball_missing()
        db_manager.delete_all_blue_ball_missing()
        
        # 遍历每一期，计算遗漏次数并保存
        for idx, result in enumerate(all_results):
            issue = result['issue']
            
            # 计算该期的遗漏次数
            red_missing, blue_missing = calculator.calculate_all_missing_for_issue(all_results, idx)
            
            # 保存到数据库
            db_manager.insert_red_ball_missing(issue, red_missing)
            db_manager.insert_blue_ball_missing(issue, blue_missing)
            
            processed_count += 1
            
            # 每处理 100 期打印一次进度
            if processed_count % 100 == 0:
               print(f"已处理 {processed_count}/{total_count} 期")
        
        elapsed_time = time.time() - start_time
        
        return jsonify({
            'success': True,
            'message': f'计算完成！共处理 {total_count} 期数据',
            'total': total_count,
            'processed': processed_count,
            'elapsed_seconds': round(elapsed_time, 2)
        })
        
    except Exception as e:
       print(f"计算遗漏次数错误：{e}")
       return jsonify({'error': str(e)}), 500


# ========== 大乐透路由 ==========

@app.route('/dlt')
def dlt_index():
    """大乐透首页"""
    try:
        latest_results = dlt_db_manager.get_recent_results(1)
        
        if not latest_results:
            return render_template('dlt_index.html', error="暂无数据，请先更新数据")
        
        latest = latest_results[0]
        all_results = dlt_db_manager.get_all_results(order_by='draw_date')
        
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5']],
                'blue_balls': [result.get('blue_1', 0), result.get('blue_2', 0)],
                'draw_date': str(result['draw_date'])
            })
        
        missing_stats = dlt_calculator.calculate_missing_values(formatted_results)
        
        if missing_stats:
            latest_missing = missing_stats[-1]
            ranking = dlt_calculator.get_current_missing_ranking(latest_missing)
            hot_numbers, cold_numbers = dlt_calculator.classify_hot_cold_numbers(latest_missing)
            analysis = dlt_calculator.analyze_issue(latest, latest_missing)
            
            return render_template('dlt_index.html',
                                 latest=latest,
                                 analysis=analysis.to_dict(),
                                 red_ranking=ranking['red_ranking'],
                                 blue_ranking=ranking['blue_ranking'],
                                 hot_numbers=hot_numbers,
                                 cold_numbers=cold_numbers)
        else:
            return render_template('dlt_index.html', latest=latest, error="无法计算遗漏值")
            
    except Exception as e:
        return render_template('dlt_index.html', error=f"加载数据失败：{str(e)}", latest=None)


@app.route('/dlt/history')
def dlt_history():
    """大乐透历史数据"""
    try:
        page = request.args.get('page', 1, type=int)
        per_page = 20
        
        all_results = dlt_db_manager.get_all_results(order_by='draw_date')
        
        results_list = []
        for result in all_results:
            results_list.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5']],
                'blue_balls': [result.get('blue_1', 0), result.get('blue_2', 0)],
                'draw_date': str(result['draw_date']),
                'region': result.get('region', '')
            })
        
        if results_list:
            results_for_calc = results_list.copy()
            missing_stats = dlt_calculator.calculate_missing_values(results_for_calc)
            results_list.reverse()
        
        total = len(results_list)
        start_idx = (page - 1) * per_page
        end_idx = start_idx + per_page
        paginated_results = results_list[start_idx:end_idx]
        
        if results_list and missing_stats:
            for i, result in enumerate(paginated_results):
                reverse_idx = start_idx + i
                forward_idx = len(results_list) - 1 - reverse_idx
                
                if 0 <= forward_idx < len(missing_stats):
                    analysis = dlt_calculator.analyze_issue(result, missing_stats[forward_idx])
                    result['odd_even'] = analysis.red_odd_even
                    result['red_sum'] = analysis.red_sum
                    result['blue_sum'] = analysis.blue_sum
                    result['red_balls_missing'] = analysis.red_missing_values
        else:
            for result in paginated_results:
                result['odd_even'] = '-'
                result['red_sum'] = 0
                result['blue_sum'] = 0
        
        total_pages = (total + per_page - 1) // per_page
        page_range = 10
        start_page = max(1, page - page_range // 2)
        end_page = min(total_pages, start_page + page_range - 1)
        
        if end_page - start_page + 1 < page_range:
            start_page = max(1, end_page - page_range + 1)
        
        return render_template('dlt_history.html',
                             results=paginated_results,
                             current_page=page,
                             total_pages=total_pages,
                             start_page=start_page,
                             end_page=end_page,
                             total=total)
                              
    except Exception as e:
        return render_template('dlt_history.html', 
                             error=f"加载历史数据失败：{str(e)}",
                             results=[],
                             current_page=page,
                             total_pages=0,
                             start_page=1,
                             end_page=0,
                             total=0)


@app.route('/dlt/analysis/<issue>')
def dlt_analysis(issue):
    """大乐透单期详情"""
    try:
        all_results = dlt_db_manager.get_all_results(order_by='draw_date')
        
        target_result = None
        target_idx = -1
        for idx, result in enumerate(all_results):
            if result['issue'] == issue:
                target_result = result
                target_idx = idx
                break
        
        if not target_result:
            return render_template('dlt_analysis.html', error=f"未找到期号 {issue} 的数据")
        
        formatted_result = {
            'issue': target_result['issue'],
            'red_balls': [target_result['red_1'], target_result['red_2'],
                         target_result['red_3'], target_result['red_4'],
                         target_result['red_5']],
            'blue_balls': [target_result.get('blue_1', 0), target_result.get('blue_2', 0)],
            'draw_date': str(target_result['draw_date'])
        }
        
        missing_stats = dlt_calculator.calculate_missing_values(all_results)
        
        target_missing = None
        for stat in missing_stats:
            if stat.issue == issue:
                target_missing = stat
                break
        
        if target_missing:
            analysis_result = dlt_calculator.analyze_issue(formatted_result, target_missing)
            
            number_details = []
            for ball in formatted_result['red_balls']:
                idx = formatted_result['red_balls'].index(ball)
                number_details.append({
                    'type': '前区',
                    'number': ball,
                    'missing': analysis_result.red_missing_values[idx]
                })
            
            for i, ball in enumerate(formatted_result['blue_balls']):
                number_details.append({
                    'type': '后区',
                    'number': ball,
                    'missing': analysis_result.blue_missing_values[i]
                })
            
            prev_issue_data = None
            prev_analysis = None
            if target_idx > 0:
                prev_result = all_results[target_idx - 1]
                prev_issue_data = {
                    'issue': prev_result['issue'],
                    'red_balls': [prev_result['red_1'], prev_result['red_2'],
                                 prev_result['red_3'], prev_result['red_4'],
                                 prev_result['red_5']],
                    'blue_balls': [prev_result.get('blue_1', 0), prev_result.get('blue_2', 0)],
                    'draw_date': str(prev_result['draw_date'])
                }
                for stat in missing_stats:
                    if stat.issue == prev_result['issue']:
                        prev_missing_groups = dlt_calculator.calculate_all_red_missing_groups(stat)
                        prev_analysis = {
                            'missing_groups': {str(k): v for k, v in prev_missing_groups.items()}
                        }
                        break
            
            next_issue_data = None
            next_analysis = None
            if target_idx < len(all_results) - 1 and target_idx >= 0:
                next_result = all_results[target_idx + 1]
                next_issue_data = {
                    'issue': next_result['issue'],
                    'red_balls': [next_result['red_1'], next_result['red_2'],
                                 next_result['red_3'], next_result['red_4'],
                                 next_result['red_5']],
                    'blue_balls': [next_result.get('blue_1', 0), next_result.get('blue_2', 0)],
                    'draw_date': str(next_result['draw_date'])
                }
                for stat in missing_stats:
                    if stat.issue == next_result['issue']:
                        next_missing_groups = dlt_calculator.calculate_all_red_missing_groups(stat)
                        next_analysis = {
                            'missing_groups': {str(k): v for k, v in next_missing_groups.items()}
                        }
                        break
            else:
                simulated_groups = {}
                current_drawn_red_balls = set(analysis_result.red_balls)
                for red_num in range(1, 36):
                    if red_num in current_drawn_red_balls:
                        missing_val = 0
                    else:
                        missing_val = target_missing.red_missing.get(red_num, 0) + 1
                    group_key = 9 if missing_val >= 9 else missing_val
                    if group_key not in simulated_groups:
                        simulated_groups[group_key] = []
                    simulated_groups[group_key].append(red_num)
                next_analysis = {
                    'missing_groups': {str(k): v for k, v in simulated_groups.items()},
                    'no_next_draw': True
                }
            
            return render_template('dlt_analysis.html',
                                 issue_data=formatted_result,
                                 analysis=analysis_result.to_dict(),
                                 number_details=number_details,
                                 prev_issue_data=prev_issue_data,
                                 prev_analysis=prev_analysis,
                                 next_issue_data=next_issue_data,
                                 next_analysis=next_analysis)
        else:
            return render_template('dlt_analysis.html', 
                                 issue_data=formatted_result,
                                 error="无法计算遗漏值")
                                  
    except Exception as e:
        return render_template('dlt_analysis.html', 
                             error=f"加载分析数据失败：{str(e)}",
                             issue_data=None)


@app.route('/dlt/missing-groups')
def dlt_missing_groups():
    """大乐透历史遗漏分组"""
    try:
        page = request.args.get('page', 1, type=int)
        per_page = 10
        
        all_results = dlt_db_manager.get_all_results(order_by='draw_date')
        
        if not all_results:
            return render_template('dlt_missing_groups.html', error="暂无数据，请先更新数据")
        
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result['red_1'], result['red_2'], result['red_3'],
                             result['red_4'], result['red_5']],
                'blue_balls': [result.get('blue_1', 0), result.get('blue_2', 0)],
                'draw_date': str(result['draw_date'])
            })
        
        missing_stats = dlt_calculator.calculate_missing_values(formatted_results)
        
        issues_with_groups = []
        for i, stat in enumerate(missing_stats):
            missing_groups = dlt_calculator.calculate_all_red_missing_groups(stat)
            result = formatted_results[i] if i < len(formatted_results) else None
            
            if result:
                red_missing_details = []
                for ball in result['red_balls']:
                    missing_val = stat.red_missing.get(ball, 0)
                    red_missing_details.append({
                        'ball': ball,
                        'missing': missing_val
                    })
                red_missing_details.sort(key=lambda x: x['missing'])
                
                issues_with_groups.append({
                    'issue': result['issue'],
                    'draw_date': result['draw_date'],
                    'red_balls': result['red_balls'],
                    'blue_balls': result['blue_balls'],
                    'missing_groups': {str(k): v for k, v in missing_groups.items()},
                    'red_missing_details': red_missing_details
                })
        
        issues_with_groups.reverse()
        
        total = len(issues_with_groups)
        total_pages = (total + per_page - 1) // per_page
        
        if page < 1:
            page = 1
        elif page > total_pages:
            page = total_pages
        
        start_idx = (page - 1) * per_page
        end_idx = start_idx + per_page
        paginated_issues = issues_with_groups[start_idx:end_idx]
        
        start_page = max(1, page - 2)
        end_page = min(total_pages, page + 2)
        
        return render_template('dlt_missing_groups.html',
                             issues=paginated_issues,
                             current_page=page,
                             total_pages=total_pages,
                             start_page=start_page,
                             end_page=end_page,
                             total_count=total)
    except Exception as e:
        return render_template('dlt_missing_groups.html', error=f"加载数据失败：{str(e)}")


@app.route('/dlt/api/update_data', methods=['POST'])
@require_password
def dlt_update_data():
    """API: 更新大乐透最新数据"""
    try:
        new_results = dlt_crawler.fetch_latest_data()
        
        if not new_results:
            return jsonify({'success': False, 'message': '抓取数据失败'})
        
        inserted_count = 0
        for result in new_results:
            if dlt_crawler.validate_result(result):
                dlt_db_manager.insert_lottery_result(result)
                inserted_count += 1
        
        return jsonify({
            'success': True,
            'message': f'成功更新 {inserted_count} 条大乐透数据',
            'count': inserted_count
        })
        
    except Exception as e:
        return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})


@app.route('/dlt/api/update_all_history', methods=['POST'])
@require_password
def dlt_update_all_history():
    """API: 更新大乐透所有历史数据"""
    try:
        all_results = dlt_crawler.fetch_all_history(max_pages=150)
        
        if not all_results:
            return jsonify({'success': False, 'message': '抓取历史数据失败'})
        
        return jsonify({
            'success': True,
            'message': f'成功更新 {len(all_results)} 条大乐透历史数据',
            'count': len(all_results),
            'total': len(all_results)
        })
        
    except Exception as e:
        return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})


@app.route('/kl8')
def kl8_index():
    """快乐8首页"""
    try:
        latest_results = kl8_db_manager.get_recent_results(1)
        if not latest_results:
            return render_template('kl8_index.html', error="暂无数据，请先更新数据")
        
        latest = latest_results[0]
        all_results = kl8_db_manager.get_all_results(order_by='draw_date')
        
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result[f'red_{i}'] for i in range(1, 21)],
                'draw_date': str(result['draw_date'])
            })
            
        missing_stats = kl8_calculator.calculate_missing_values(formatted_results)
        
        if missing_stats:
            latest_missing = missing_stats[-1]
            ranking = kl8_calculator.get_current_missing_ranking(latest_missing)
            hot_numbers, cold_numbers = kl8_calculator.classify_hot_cold_numbers(latest_missing)
            analysis = kl8_calculator.analyze_issue(latest, latest_missing)
            
            return render_template('kl8_index.html',
                                 latest=latest,
                                 analysis=analysis.to_dict(),
                                 red_ranking=ranking['red_ranking'],
                                 hot_numbers=hot_numbers,
                                 cold_numbers=cold_numbers)
        else:
            return render_template('kl8_index.html', latest=latest, error="无法计算遗漏值")
            
    except Exception as e:
        return render_template('kl8_index.html', error=f"加载数据失败：{str(e)}", latest=None)


@app.route('/kl8/history')
def kl8_history():
    """快乐8历史数据"""
    try:
        page = request.args.get('page', 1, type=int)
        per_page = 20
        
        all_results = kl8_db_manager.get_all_results(order_by='draw_date')
        
        results_list = []
        for result in all_results:
            results_list.append({
                'issue': result['issue'],
                'red_balls': [result[f'red_{i}'] for i in range(1, 21)],
                'draw_date': str(result['draw_date']),
                'region': result.get('region', '')
            })
            
        if results_list:
            results_for_calc = results_list.copy()
            missing_stats = kl8_calculator.calculate_missing_values(results_for_calc)
            results_list.reverse()
            
        total = len(results_list)
        start_idx = (page - 1) * per_page
        end_idx = start_idx + per_page
        paginated_results = results_list[start_idx:end_idx]
        
        if results_list and missing_stats:
            for i, result in enumerate(paginated_results):
                reverse_idx = start_idx + i
                forward_idx = len(results_list) - 1 - reverse_idx
                
                if 0 <= forward_idx < len(missing_stats):
                    analysis = kl8_calculator.analyze_issue(result, missing_stats[forward_idx])
                    result['odd_even'] = analysis.red_odd_even
                    result['red_sum'] = analysis.red_sum
                    result['max_red_missing'] = analysis.max_red_missing
                    result['red_balls_missing'] = analysis.red_missing_values
        else:
            for result in paginated_results:
                result['odd_even'] = '-'
                result['red_sum'] = 0
                result['max_red_missing'] = 0
                result['red_balls_missing'] = [0] * 20
                
        total_pages = (total + per_page - 1) // per_page
        page_range = 10
        start_page = max(1, page - page_range // 2)
        end_page = min(total_pages, start_page + page_range - 1)
        
        if end_page - start_page + 1 < page_range:
            start_page = max(1, end_page - page_range + 1)
            
        return render_template('kl8_history.html',
                             results=paginated_results,
                             current_page=page,
                             total_pages=total_pages,
                             start_page=start_page,
                             end_page=end_page,
                             total=total)
                             
    except Exception as e:
        return render_template('kl8_history.html', 
                             error=f"加载历史数据失败：{str(e)}",
                             results=[],
                             current_page=page,
                             total_pages=0,
                             start_page=1,
                             end_page=0,
                             total=0)


@app.route('/kl8/analysis/<issue>')
def kl8_analysis(issue):
    """快乐8单期详情分析页面"""
    try:
        all_results = kl8_db_manager.get_all_results(order_by='draw_date')
        
        target_result = None
        target_idx = -1
        for idx, result in enumerate(all_results):
            if result['issue'] == issue:
                target_result = result
                target_idx = idx
                break
                
        if not target_result:
            return render_template('kl8_analysis.html', error=f"未找到期号 {issue} 的数据")
            
        formatted_result = {
            'issue': target_result['issue'],
            'red_balls': [target_result[f'red_{i}'] for i in range(1, 21)],
            'draw_date': str(target_result['draw_date'])
        }
        
        missing_stats = kl8_calculator.calculate_missing_values(all_results)
        
        target_missing = None
        for stat in missing_stats:
            if stat.issue == issue:
                target_missing = stat
                break
                
        if target_missing:
            analysis_result = kl8_calculator.analyze_issue(formatted_result, target_missing)
            
            number_details = []
            for i, ball in enumerate(formatted_result['red_balls']):
                number_details.append({
                    'type': '红球',
                    'number': ball,
                    'missing': analysis_result.red_missing_values[i]
                })
                
            prev_issue_data = None
            prev_analysis = None
            if target_idx > 0:
                prev_result = all_results[target_idx - 1]
                prev_issue_data = {
                    'issue': prev_result['issue'],
                    'red_balls': [prev_result[f'red_{i}'] for i in range(1, 21)],
                    'draw_date': str(prev_result['draw_date'])
                }
                for stat in missing_stats:
                    if stat.issue == prev_result['issue']:
                        prev_missing_groups = kl8_calculator.calculate_all_red_missing_groups(stat)
                        prev_analysis = {
                            'missing_groups': {str(k): v for k, v in prev_missing_groups.items()}
                        }
                        break
                        
            next_issue_data = None
            next_analysis = None
            if target_idx < len(all_results) - 1 and target_idx >= 0:
                next_result = all_results[target_idx + 1]
                next_issue_data = {
                    'issue': next_result['issue'],
                    'red_balls': [next_result[f'red_{i}'] for i in range(1, 21)],
                    'draw_date': str(next_result['draw_date'])
                }
                for stat in missing_stats:
                    if stat.issue == next_result['issue']:
                        next_missing_groups = kl8_calculator.calculate_all_red_missing_groups(stat)
                        next_analysis = {
                            'missing_groups': {str(k): v for k, v in next_missing_groups.items()}
                        }
                        break
            else:
                simulated_groups = {}
                current_drawn_red_balls = set(analysis_result.red_balls)
                for red_num in range(1, 81):
                    if red_num in current_drawn_red_balls:
                        missing_val = 0
                    else:
                        missing_val = target_missing.red_missing.get(red_num, 0) + 1
                    group_key = 9 if missing_val >= 9 else missing_val
                    if group_key not in simulated_groups:
                        simulated_groups[group_key] = []
                    simulated_groups[group_key].append(red_num)
                next_analysis = {
                    'missing_groups': {str(k): v for k, v in simulated_groups.items()},
                    'no_next_draw': True
                }
                
            return render_template('kl8_analysis.html',
                                 issue_data=formatted_result,
                                 analysis=analysis_result.to_dict(),
                                 number_details=number_details,
                                 prev_issue_data=prev_issue_data,
                                 prev_analysis=prev_analysis,
                                 next_issue_data=next_issue_data,
                                 next_analysis=next_analysis)
        else:
            return render_template('kl8_analysis.html',
                                 issue_data=formatted_result,
                                 error="无法计算遗漏值")
                                 
    except Exception as e:
        return render_template('kl8_analysis.html',
                             error=f"加载分析数据失败：{str(e)}",
                             issue_data=None)


@app.route('/kl8/missing_groups')
def kl8_missing_groups():
    """快乐8历史遗漏分组"""
    try:
        page = request.args.get('page', 1, type=int)
        per_page = 10
        
        all_results = kl8_db_manager.get_all_results(order_by='draw_date')
        if not all_results:
            return render_template('kl8_missing_groups.html', error="暂无数据，请先更新数据")
            
        formatted_results = []
        for result in all_results:
            formatted_results.append({
                'issue': result['issue'],
                'red_balls': [result[f'red_{i}'] for i in range(1, 21)],
                'draw_date': str(result['draw_date'])
            })
            
        missing_stats = kl8_calculator.calculate_missing_values(formatted_results)
        
        issues_with_groups = []
        for i, stat in enumerate(missing_stats):
            missing_groups = kl8_calculator.calculate_all_red_missing_groups(stat)
            result = formatted_results[i] if i < len(formatted_results) else None
            
            if result:
                red_missing_details = []
                for ball in result['red_balls']:
                    missing_val = stat.red_missing.get(ball, 0)
                    red_missing_details.append({
                        'ball': ball,
                        'missing': missing_val
                    })
                red_missing_details.sort(key=lambda x: x['missing'])
                
                issues_with_groups.append({
                    'issue': result['issue'],
                    'draw_date': result['draw_date'],
                    'red_balls': result['red_balls'],
                    'missing_groups': {str(k): v for k, v in missing_groups.items()},
                    'red_missing_details': red_missing_details
                })
                
        issues_with_groups.reverse()
        
        total = len(issues_with_groups)
        total_pages = (total + per_page - 1) // per_page
        
        if page < 1:
            page = 1
        elif page > total_pages:
            page = total_pages
            
        start_idx = (page - 1) * per_page
        end_idx = start_idx + per_page
        paginated_issues = issues_with_groups[start_idx:end_idx]
        
        start_page = max(1, page - 2)
        end_page = min(total_pages, page + 2)
        
        return render_template('kl8_missing_groups.html',
                             issues=paginated_issues,
                             current_page=page,
                             total_pages=total_pages,
                             start_page=start_page,
                             end_page=end_page,
                             total_count=total)
                             
    except Exception as e:
        return render_template('kl8_missing_groups.html', error=f"加载数据失败：{str(e)}")


@app.route('/kl8/api/update_data', methods=['POST'])
@require_password
def kl8_update_data():
    """API: 更新快乐8最新数据"""
    try:
        new_results = kl8_crawler.fetch_latest_data()
        
        if not new_results:
            return jsonify({'success': False, 'message': '抓取数据失败'})
            
        inserted_count = 0
        for result in new_results:
            if kl8_crawler.validate_result(result):
                kl8_db_manager.insert_lottery_result(result)
                inserted_count += 1
                
        return jsonify({
            'success': True,
            'message': f'成功更新 {inserted_count} 条快乐8数据',
            'count': inserted_count
        })
    except Exception as e:
        return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})


@app.route('/kl8/api/update_all_history', methods=['POST'])
@require_password
def kl8_update_all_history():
    """API: 更新快乐8历史数据"""
    try:
        all_results = kl8_crawler.fetch_all_history(max_pages=70)
        if not all_results:
            return jsonify({'success': False, 'message': '抓取历史数据失败'})
            
        return jsonify({
            'success': True,
            'message': f'成功更新 {len(all_results)} 条快乐8历史数据',
            'count': len(all_results),
            'total': len(all_results)
        })
    except Exception as e:
        return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})


@app.route('/kl8/api/calculate_missing_tables', methods=['POST'])
@require_password
def kl8_calculate_missing_tables():
    """API: 一键计算快乐8遗漏次数表"""
    try:
        import time
        start_time = time.time()
        
        # 获取所有开奖数据（升序）
        all_results = kl8_db_manager.get_all_results(order_by='draw_date')
        
        if not all_results:
            return jsonify({'error': '没有快乐8开奖数据'}), 400
            
        total_count = len(all_results)
        processed_count = 0
        
        # 清空旧的遗漏次数表
        kl8_db_manager.delete_all_red_ball_missing()
        
        # 遍历计算每一期并入库
        for idx, result in enumerate(all_results):
            issue = result['issue']
            red_missing, _ = kl8_calculator.calculate_all_missing_for_issue(all_results, idx)
            kl8_db_manager.insert_red_ball_missing(issue, red_missing)
            processed_count += 1
            
        elapsed_time = time.time() - start_time
        
        return jsonify({
            'success': True,
            'message': f'计算完成！共处理 {total_count} 期数据',
            'total': total_count,
            'processed': processed_count,
            'elapsed_seconds': round(elapsed_time, 2)
        })
        
    except Exception as e:
        return jsonify({'error': str(e)}), 500


@app.route('/video/search')
def video_search_page():
    """视频搜索页面"""
    return render_template('video_search.html')


@app.route('/api/video/query')
def api_video_query():
    """视频搜索 API"""
    wd = request.args.get('wd', '').strip()
    if not wd:
        return jsonify({'success': False, 'message': '搜索关键词不能为空', 'list': []})
    try:
        results = search_aggregate(wd)
        return jsonify({'success': True, 'list': results})
    except Exception as e:
        return jsonify({'success': False, 'message': f'搜索发生异常: {str(e)}', 'list': []})


@app.route('/api/video/stream_query')
def api_video_stream_query():
    """流式视频搜索 API (Server-Sent Events)"""
    wd = request.args.get('wd', '').strip()
    if not wd:
        return Response("data: {\"error\": \"搜索关键词不能为空\"}\n\n", mimetype='text/event-stream')

    def generate():
        try:
            for chunk in search_stream_generator(wd):
                data_str = json.dumps(chunk, ensure_ascii=False)
                yield f"data: {data_str}\n\n"
            yield "data: [DONE]\n\n"
        except Exception as e:
            err_data = json.dumps({"error": str(e)}, ensure_ascii=False)
            yield f"data: {err_data}\n\n"

    return Response(stream_with_context(generate()), mimetype='text/event-stream')



@app.route('/api/video/tvbox_sources')
def api_tvbox_sources():
    """解密获取 TVBox 订阅源列表"""
    try:
        config = decrypt_tvbox_config()
        sites = config.get('sites', [])
        return jsonify({'success': True, 'sites': sites})
    except Exception as e:
        return jsonify({'success': False, 'message': f'获取TVBox配置失败: {str(e)}', 'sites': []})


def register_digit_lottery(code, info, db_mgr, calc, crw):
    """统一注册数字排列型彩种（福彩3D、排列3、排列5）页面与 API 路由"""
    db_mgr.initialize()

    def _index():
        try:
            latest_results = db_mgr.get_recent_results(1)
            if not latest_results:
                return render_template('digit_index.html', info=info, error="暂无数据，请先点击「立即更新」或「全量历史同步」")
            latest = latest_results[0]
            all_results = db_mgr.get_all_results(order_by='draw_date')
            missing_stats = calc.calculate_missing_values(all_results)
            if not missing_stats:
                return render_template('digit_index.html', info=info, latest=latest, error="无法计算遗漏值")
            latest_missing = missing_stats[-1]
            ranking = calc.get_current_missing_ranking(latest_missing)
            hot_numbers, cold_numbers = calc.classify_hot_cold_numbers(latest_missing)
            analysis = calc.analyze_issue(latest, latest_missing)
            return render_template(
                'digit_index.html',
                info=info,
                latest=latest,
                analysis=analysis.to_dict(),
                red_ranking=ranking['red_ranking'],
                hot_numbers=hot_numbers,
                cold_numbers=cold_numbers,
            )
        except Exception as e:
            return render_template('digit_index.html', info=info, error=f"加载数据失败：{str(e)}")

    def _history():
        page = request.args.get('page', 1, type=int)
        per_page = 20
        try:
            all_results = db_mgr.get_all_results(order_by='draw_date')
            results_list = [
                {
                    'issue': r['issue'],
                    'red_balls': [r[f'red_{i}'] for i in range(1, info['ball_count'] + 1)],
                    'draw_date': str(r['draw_date']),
                    'region': r.get('region', ''),
                }
                for r in all_results
            ]
            missing_stats = calc.calculate_missing_values(results_list) if results_list else []
            results_list.reverse()
            total = len(results_list)
            start_idx = (page - 1) * per_page
            paginated = results_list[start_idx:start_idx + per_page]
            for i, item in enumerate(paginated):
                forward_idx = total - 1 - (start_idx + i)
                if 0 <= forward_idx < len(missing_stats):
                    analysis = calc.analyze_issue(item, missing_stats[forward_idx])
                    item['odd_even'] = analysis.red_odd_even
                    item['red_sum'] = analysis.red_sum
                    item['span_value'] = analysis.span_value
                    item['max_red_missing'] = analysis.max_red_missing
                    item['red_balls_missing'] = analysis.red_missing_values
                else:
                    item['odd_even'] = '-'
                    item['red_sum'] = 0
                    item['span_value'] = 0
                    item['max_red_missing'] = 0
                    item['red_balls_missing'] = [0] * info['ball_count']
            total_pages = (total + per_page - 1) // per_page
            start_page = max(1, page - 4)
            end_page = min(total_pages, start_page + 9)
            return render_template(
                'digit_history.html',
                info=info,
                results=paginated,
                current_page=page,
                total_pages=total_pages,
                start_page=start_page,
                end_page=end_page,
                total=total,
            )
        except Exception as e:
            return render_template(
                'digit_history.html',
                info=info,
                error=f"加载历史数据失败：{str(e)}",
                results=[],
                current_page=page,
                total_pages=0,
                start_page=1,
                end_page=0,
                total=0,
            )

    def _analysis(issue):
        try:
            all_results = db_mgr.get_all_results(order_by='draw_date')
            target = next((r for r in all_results if r['issue'] == issue), None)
            if not target:
                return render_template('digit_analysis.html', info=info, issue=issue, error=f"未找到期号 {issue} 的数据")
            missing_stats = calc.calculate_missing_values(all_results)
            target_missing = next((m for m in missing_stats if m.issue == issue), None)
            if not target_missing:
                return render_template('digit_analysis.html', info=info, issue=issue, error="无法计算该期遗漏数据")
            analysis = calc.analyze_issue(target, target_missing)
            number_details = [
                {
                    'pos': info['pos_labels'][i],
                    'number': b,
                    'missing': analysis.red_missing_values[i],
                }
                for i, b in enumerate(analysis.red_balls)
            ]
            return render_template(
                'digit_analysis.html',
                info=info,
                issue=issue,
                analysis=analysis.to_dict(),
                number_details=number_details,
            )
        except Exception as e:
            return render_template('digit_analysis.html', info=info, issue=issue, error=f"加载失败：{str(e)}")

    def _missing_groups():
        page = request.args.get('page', 1, type=int)
        per_page = 20
        try:
            all_results = db_mgr.get_all_results(order_by='draw_date')
            missing_stats = calc.calculate_missing_values(all_results)
            issues = []
            for idx in range(len(all_results) - 1, -1, -1):
                r = all_results[idx]
                stat = missing_stats[idx]
                analysis = calc.analyze_issue(r, stat)
                issues.append({
                    'issue': r['issue'],
                    'draw_date': str(r['draw_date']),
                    'drawn_balls': analysis.red_balls,
                    'drawn_set': set(analysis.red_balls),
                    'groups': analysis.missing_groups,
                })
            total = len(issues)
            start_idx = (page - 1) * per_page
            paginated = issues[start_idx:start_idx + per_page]
            total_pages = (total + per_page - 1) // per_page
            return render_template(
                'digit_missing_groups.html',
                info=info,
                issues=paginated,
                current_page=page,
                total_pages=total_pages,
                start_page=max(1, page - 2),
                end_page=min(total_pages, page + 2),
                total_count=total,
            )
        except Exception as e:
            return render_template('digit_missing_groups.html', info=info, issues=[], current_page=1, total_pages=0, start_page=1, end_page=0, total_count=0, error=f"加载失败：{str(e)}")

    @require_password
    def _update_data():
        try:
            new_results = crw.fetch_latest_data()
            if not new_results:
                return jsonify({'success': False, 'message': '抓取数据失败'})
            inserted = 0
            for item in new_results:
                if crw.validate_result(item):
                    db_mgr.insert_lottery_result(item)
                    inserted += 1
            return jsonify({'success': True, 'message': f'成功更新 {inserted} 条{info["title"]}数据', 'count': inserted})
        except Exception as e:
            return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})

    @require_password
    def _update_all_history():
        try:
            all_results = crw.fetch_all_history(max_pages=80)
            if not all_results:
                return jsonify({'success': False, 'message': '抓取历史数据失败'})
            return jsonify({'success': True, 'message': f'成功更新 {len(all_results)} 条{info["title"]}历史数据', 'count': len(all_results)})
        except Exception as e:
            return jsonify({'success': False, 'message': f'更新失败：{str(e)}'})

    @require_password
    def _calculate_missing_tables():
        try:
            import time
            start_time = time.time()
            all_results = db_mgr.get_all_results(order_by='draw_date')
            if not all_results:
                return jsonify({'success': False, 'error': f'没有{info["title"]}开奖数据'}), 400
            db_mgr.delete_all_red_ball_missing()
            for idx, r in enumerate(all_results):
                red_missing, _ = calc.calculate_all_missing_for_issue(all_results, idx)
                db_mgr.insert_red_ball_missing(r['issue'], red_missing)
            elapsed = round(time.time() - start_time, 2)
            return jsonify({'success': True, 'message': f'计算完成！共处理 {len(all_results)} 期数据（耗时 {elapsed} 秒）', 'processed': len(all_results), 'elapsed_seconds': elapsed})
        except Exception as e:
            return jsonify({'success': False, 'error': str(e)}), 500

    app.add_url_rule(f'/{code}', endpoint=f'{code}_index', view_func=_index)
    app.add_url_rule(f'/{code}/history', endpoint=f'{code}_history', view_func=_history)
    app.add_url_rule(f'/{code}/analysis/<issue>', endpoint=f'{code}_analysis', view_func=_analysis)
    app.add_url_rule(f'/{code}/missing_groups', endpoint=f'{code}_missing_groups', view_func=_missing_groups)
    app.add_url_rule(f'/{code}/api/update_data', endpoint=f'{code}_update_data', view_func=_update_data, methods=['POST'])
    app.add_url_rule(f'/{code}/api/update_all_history', endpoint=f'{code}_update_all_history', view_func=_update_all_history, methods=['POST'])
    app.add_url_rule(f'/{code}/api/calculate_missing_tables', endpoint=f'{code}_calculate_missing_tables', view_func=_calculate_missing_tables, methods=['POST'])


register_digit_lottery(
    'fc3d',
    {
        'code': 'fc3d',
        'title': '福彩3D',
        'icon': '🎲',
        'subtitle': '每日开奖：百位、十位、个位（0~9 三位数字，允许重复）',
        'ball_count': 3,
        'pos_labels': ['百位', '十位', '个位'],
        'primary_color': '#2e7d32',
        'bg_gradient': 'linear-gradient(135deg, #2e7d32 0%, #66bb6a 100%)',
        'card_gradient': 'linear-gradient(135deg, #43a047 0%, #81c784 100%)',
    },
    fc3d_db_manager,
    fc3d_calculator,
    fc3d_crawler,
)
register_digit_lottery(
    'pl3',
    {
        'code': 'pl3',
        'title': '排列3',
        'icon': '🎯',
        'subtitle': '每日开奖：百位、十位、个位（0~9 三位数字，允许重复）',
        'ball_count': 3,
        'pos_labels': ['百位', '十位', '个位'],
        'primary_color': '#00897b',
        'bg_gradient': 'linear-gradient(135deg, #00695c 0%, #26a69a 100%)',
        'card_gradient': 'linear-gradient(135deg, #00897b 0%, #4db6ac 100%)',
    },
    pl3_db_manager,
    pl3_calculator,
    pl3_crawler,
)
register_digit_lottery(
    'pl5',
    {
        'code': 'pl5',
        'title': '排列5',
        'icon': '🏆',
        'subtitle': '每日开奖：万位、千位、百位、十位、个位（0~9 五位数字，允许重复）',
        'ball_count': 5,
        'pos_labels': ['万位', '千位', '百位', '十位', '个位'],
        'primary_color': '#8e24aa',
        'bg_gradient': 'linear-gradient(135deg, #6a1b9a 0%, #ab47bc 100%)',
        'card_gradient': 'linear-gradient(135deg, #8e24aa 0%, #ba68c8 100%)',
    },
    pl5_db_manager,
    pl5_calculator,
    pl5_crawler,
)


if __name__ == '__main__':
    # 初始化数据库
    db_manager.initialize()
    dlt_db_manager.initialize()
    kl8_db_manager.initialize()
    fc3d_db_manager.initialize()
    pl3_db_manager.initialize()
    pl5_db_manager.initialize()
    
    # 启动 Flask 应用
    app.run(debug=True, host='0.0.0.0', port=80)
