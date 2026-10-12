$(function(){
	$('a[href="#"]:not(.back-to-top)').on('click', function(e){
		e.preventDefault();
	});
	
	$('#panel2 nav.side-nav').html($('nav.side-nav:not(#panel2 nav.side-nav)').html()); // copies nav markup to header for use in mobile view
	var url = window.location.href;

	$('nav.side-nav .side-nav__body > ul > li a[href="' + url + '"]').addClass('active').parents('li').addClass('active');
	
	$('nav.side-nav .side-nav__body > ul li.active > span > a.active').each(function(){
		$(this).parent().html($(this).html()); // remove anchor.
	});
	
	$('nav.side-nav .side-nav__body > ul > li.active > a.active').each(function(){
		$(this).parent().html('<span>' + $(this).html() + '</span>'); // remove anchor and place link text in a span.
	});
	
	/* Expands navigation section that the current page is in. [END] */
	
});